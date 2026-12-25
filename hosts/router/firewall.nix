{
  LT,
  lib,
  config,
  pkgs,
  ...
}:
let
  edgeAddress = LT.hosts.chromebox.interconnect.IPv4;

  nft = "${lib.getExe' pkgs.nftables "nft"}";
  flowtableScript = pkgs.writeShellScript "router-flowtable" ''
    set -eu

    wan_rule='ct state { established, related } iifname "ppp0" flow add @f'
    lan_rule='ct state { established, related } iifname "br-lan" oifname "ppp0" flow add @f'

    delete_flow_rules() {
      filter=$1
      handles=$(
        ${nft} -a list chain inet zhyi FILTER_FORWARD |
          grep 'flow add @f' |
          grep "$filter" |
          sed -n 's/.*# handle \([0-9][0-9]*\).*/\1/p' || true
      )
      for handle in $handles; do
        ${nft} delete rule inet zhyi FILTER_FORWARD handle "$handle"
      done
    }

    ensure_flow_rule() {
      pattern=$1
      rule=$2
      if ! ${nft} list chain inet zhyi FILTER_FORWARD | grep -Fq "$pattern"; then
        ${nft} insert rule inet zhyi FILTER_FORWARD $rule comment "router-flowtable"
      fi
    }

    i=0
    while [ ! -e /sys/class/net/br-lan ] || [ ! -e /sys/class/net/ppp0 ]; do
      sleep 1
      i=$((i + 1))
      if [ "$i" -ge 120 ]; then
        echo "router-flowtable: br-lan/ppp0 not up after 120s" >&2
        exit 1
      fi
    done

    rebuild=0
    if ! ${nft} list flowtable inet zhyi f >/dev/null 2>&1; then
      rebuild=1
    elif ! ${nft} list flowtable inet zhyi f | grep -q ppp0; then
      # PPPoE redial recreates ppp0; a stale flowtable binding must be rebuilt.
      rebuild=1
    fi

    if [ "$rebuild" -eq 1 ]; then
      delete_flow_rules 'flow add @f'
      if ${nft} list flowtable inet zhyi f >/dev/null 2>&1; then
        ${nft} delete flowtable inet zhyi f
      fi
      ${nft} -f /etc/nftables/flowtable.nft
      ensure_flow_rule 'iifname "ppp0" flow add @f' "$wan_rule"
      ensure_flow_rule 'iifname "br-lan" oifname "ppp0" flow add @f' "$lan_rule"
    else
      # One-time migration: drop unowned flow-add rules, then reassert ours.
      unowned=$(
        ${nft} -a list chain inet zhyi FILTER_FORWARD |
          grep 'flow add @f' |
          grep -v 'router-flowtable' |
          sed -n 's/.*# handle \([0-9][0-9]*\).*/\1/p' || true
      )
      for handle in $unowned; do
        ${nft} delete rule inet zhyi FILTER_FORWARD handle "$handle"
      done
      delete_flow_rules 'router-flowtable'
      ensure_flow_rule 'iifname "ppp0" flow add @f' "$wan_rule"
      ensure_flow_rule 'iifname "br-lan" oifname "ppp0" flow add @f' "$lan_rule"
    fi
  '';

  ipv4Set = name: value: ''
    set ${name} {
      type ipv4_addr
      flags constant, interval
      elements = { ${builtins.concatStringsSep ", " value} }
    }
  '';

  ipv6Set = name: value: ''
    set ${name} {
      type ipv6_addr
      flags constant, interval
      elements = { ${builtins.concatStringsSep ", " value} }
    }
  '';

  publicFirewalledPorts = [

    137
    138
    139
    445
    LT.port.CUPS
    LT.port.Rsync
    LT.port.NMEA
    LT.port.mDNS
    LT.port.qBitTorrent.WebUI
    LT.port.qBitTorrentPT.WebUI
    LT.port.qBitTorrentSeedbox.WebUI
  ];

  meshServerNames = lib.sort (a: b: LT.hosts.${a}.index < LT.hosts.${b}.index) (
    lib.attrNames (LT.hostsWithTag "server")
  );
  meshServerCount = builtins.length meshServerNames;
  meshServerOrdinals = lib.listToAttrs (
    lib.imap0 (i: n: {
      name = n;
      value = i;
    }) meshServerNames
  );
  wgPortForPair =
    a: b:
    let
      oa = meshServerOrdinals.${a};
      ob = meshServerOrdinals.${b};
    in
    LT.port.WGMesh.Start + (if oa < ob then oa * meshServerCount + ob else ob * meshServerCount + oa);
  homeLanMeshTargets = lib.filterAttrs (
    n: v: v.hasTag "server" && v.interconnect.name == "home-lan"
  ) LT.hosts;
  homeLanMeshClients = lib.filterAttrs (
    n: v:
    v.hasTag "server" && v.interconnect.name == null && v.public.IPv4 == null && v.public.IPv6 == null
  ) LT.hosts;
  homeLanMeshForwardRules = lib.concatMapStringsSep "\n" (
    n:
    let
      host = LT.hosts.${n};
      ports = map (client: wgPortForPair n client) (lib.attrNames homeLanMeshClients);
    in
    "      fib daddr type local udp dport { ${
            lib.concatMapStringsSep ", " builtins.toString ports
          } } iifname \"ppp0\" dnat ip to ${host.interconnect.IPv4}"
  ) (lib.attrNames homeLanMeshTargets);
in
{
  networking.nftables.tables.zhyi.content = lib.mkForce ''
        chain FILTER_INPUT {
          # Author's policy-accept recipe (lt-home-router): only explicit drops,
          # WAN ingress goes through PUBLIC_INPUT for the never-exposed ports.
          type filter hook input priority 5; policy accept;

          # Drop timestamp ICMP pkts
          meta l4proto icmp icmp type timestamp-reply drop
          meta l4proto icmp icmp type timestamp-request drop

          # Block Avahi multicast DNS on ZeroTier.
          iifname "zt*" udp sport 5353 reject
          iifname "zt*" udp dport 5353 reject

          iifname "ppp0" jump PUBLIC_INPUT
        }

        chain FILTER_FORWARD {
          type filter hook forward priority 5; policy accept;

          # Clamp TCP MSS
          tcp flags syn tcp option maxseg size set rt mtu

          # Allow existing connections
          ct state { established, related } accept

          # Allow DNATed connections
          ct status dnat accept

          # Block forwarding from public interface
          iifname "ppp0" drop
        }

        chain FILTER_OUTPUT {
          type filter hook output priority 5; policy accept;

          # Block Avahi multicast DNS on ZeroTier.
          oifname "zt*" udp sport 5353 reject
          oifname "zt*" udp dport 5353 reject

          # Block mDNS on WAN
          fib saddr type local oifname "ppp0" jump PUBLIC_OUTPUT
        }

        chain NAT_PREROUTING {
          type nat hook prerouting priority -95; policy accept;

          # 家庭 Web 入口只有 chromebox 一台：本机 vhost 同时在 443（内网 hairpin）
          # 与 8443（公网）上服务同一套域名。后端不在本机的公网名由 chromebox
          # 反代回原机（见 hosts/chromebox/edge-front.nix）。2222 SSH 落 chromebox。
          fib daddr type local tcp dport { 80, 443 } iifname "ppp0" dnat ip to ${LT.hosts.chromebox.interconnect.IPv4}
          fib daddr type local udp dport 443 iifname "ppp0" dnat ip to ${LT.hosts.chromebox.interconnect.IPv4}
          fib daddr type local tcp dport 2222 iifname "ppp0" dnat ip to ${edgeAddress}
          fib daddr type local tcp dport { 80, 443, 2222 } iifname "ppp0" dnat ip6 to [fc00:192:168::10]
          fib daddr type local udp dport 443 iifname "ppp0" dnat ip6 to [fc00:192:168::10]

          # Compatibility endpoints previously forwarded by OpenWrt.
          # VaultS3 is a bulk data path and terminates directly on OPI5P/NVMe.
          fib daddr type local tcp dport 8443 iifname "ppp0" dnat ip to ${LT.hosts.chromebox.interconnect.IPv4}:8443
          fib daddr type local tcp dport 4000 iifname "ppp0" dnat ip to ${LT.hosts.chromebox.interconnect.IPv4}:443

          # Palworld game server on chromebox (UDP only).
          fib daddr type local udp dport 8211 iifname "ppp0" dnat ip to ${LT.hosts.chromebox.interconnect.IPv4}

          # WireGuard mesh listeners of the home-lan servers behind the router.
    ${homeLanMeshForwardRules}

          # Minecraft servers on venus / ml-builder (Pterodactyl), TCP main + UDP query.
          fib daddr type local tcp dport 25565 iifname "ppp0" dnat ip to ${LT.hosts.venus.interconnect.IPv4}
          fib daddr type local udp dport 25565 iifname "ppp0" dnat ip to ${LT.hosts.venus.interconnect.IPv4}
          fib daddr type local tcp dport ${LT.portStr.MinecraftSecondary} iifname "ppp0" dnat ip to ${LT.hosts.ml-builder.interconnect.IPv4}
          fib daddr type local udp dport ${LT.portStr.MinecraftSecondary} iifname "ppp0" dnat ip to ${LT.hosts.ml-builder.interconnect.IPv4}
          fib daddr type local tcp dport ${LT.portStr.MinecraftTertiary} iifname "ppp0" dnat ip to ${LT.hosts.ml-builder.interconnect.IPv4}
          fib daddr type local udp dport ${LT.portStr.MinecraftTertiary} iifname "ppp0" dnat ip to ${LT.hosts.ml-builder.interconnect.IPv4}

          # Redirect LAN DNS requests to the isolated CoreDNS client namespace.
          # br-lan is the bridge ingress seen by LAN guests; eth0 covers direct
          # physical traffic.
          fib daddr type local tcp dport ${LT.portStr.DNS} iifname { "br-lan", "eth0" } dnat ip to ${config.lantian.netns.coredns-client.ipv4}:${LT.portStr.DNS}
          fib daddr type local tcp dport ${LT.portStr.DNS} iifname { "br-lan", "eth0" } dnat ip6 to [${config.lantian.netns.coredns-client.ipv6}]:${LT.portStr.DNS}
          fib daddr type local udp dport ${LT.portStr.DNS} iifname { "br-lan", "eth0" } dnat ip to ${config.lantian.netns.coredns-client.ipv4}:${LT.portStr.DNS}
          fib daddr type local udp dport ${LT.portStr.DNS} iifname { "br-lan", "eth0" } dnat ip6 to [${config.lantian.netns.coredns-client.ipv6}]:${LT.portStr.DNS}

          # Hairpin NAT follows the author's router layout: LAN clients keep using
          # public DNS, while traffic is returned to the actual home service host.
          # Web ports hairpin to the same chromebox edge as the WAN path.
          fib daddr type local tcp dport { 80, 443 } iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.chromebox.interconnect.IPv4}
          fib daddr type local tcp dport 4000 iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.chromebox.interconnect.IPv4}:443
          fib daddr type local tcp dport 8443 iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.chromebox.interconnect.IPv4}:8443

          # Palworld game server on chromebox (hairpin, before the ROCK 5C catch-all).
          fib daddr type local udp dport 8211 iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.chromebox.interconnect.IPv4}

          # Minecraft servers on venus / ml-builder (Pterodactyl, hairpin).
          fib daddr type local tcp dport 25565 iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.venus.interconnect.IPv4}
          fib daddr type local udp dport 25565 iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.venus.interconnect.IPv4}
          fib daddr type local tcp dport ${LT.portStr.MinecraftSecondary} iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.ml-builder.interconnect.IPv4}
          fib daddr type local udp dport ${LT.portStr.MinecraftSecondary} iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.ml-builder.interconnect.IPv4}
          fib daddr type local tcp dport ${LT.portStr.MinecraftTertiary} iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.ml-builder.interconnect.IPv4}
          fib daddr type local udp dport ${LT.portStr.MinecraftTertiary} iifname { "br-lan", "eth0" } ip daddr != @RESERVED_IPV4 dnat ip to ${LT.hosts.ml-builder.interconnect.IPv4}

          # All remaining public services (SSH etc.) are handled by the ROCK 5C edge.
          fib daddr type local iifname "br-lan" ip daddr != @RESERVED_IPV4 dnat ip to ${edgeAddress}
          fib daddr type local iifname "br-lan" ip6 daddr != @RESERVED_IPV6 dnat ip6 to [fc00:192:168::10]
        }

        chain NAT_INPUT {
          type nat hook input priority 105; policy accept;
        }

        chain NAT_OUTPUT {
          type nat hook output priority -95; policy accept;
        }

        chain NAT_POSTROUTING {
          type nat hook postrouting priority 105; policy accept;

          # Masquerade traffic leaving the LAN, including WAN and overlay networks.
          # lo must stay exempt (same as exam's lt-home-router): masquerading
          # locally-delivered packets rewrites their source address (observed as
          # the ZT IP), which breaks local services that validate the sender,
          # e.g. miniupnpd dropping NAT-PMP probes as "not from a LAN".
          meta nfproto ipv4 oifname != "br-lan" oifname != "lo" ip saddr @RESERVED_IPV4 masquerade

          # Masquerade DNATed (hairpin) traffic so return path goes through router
          meta nfproto ipv4 ct status dnat ip saddr @RESERVED_IPV4 masquerade

        }

        set PUBLIC_FIREWALLED_PORTS {
          type inet_service
          flags constant
          elements = {
            ${lib.concatMapStringsSep "," builtins.toString publicFirewalledPorts}
          }
        }

        chain PUBLIC_INPUT {
          tcp dport @PUBLIC_FIREWALLED_PORTS reject with tcp reset
          udp dport @PUBLIC_FIREWALLED_PORTS reject with icmpx type port-unreachable
          return
        }

        chain PUBLIC_OUTPUT {
          tcp sport @PUBLIC_FIREWALLED_PORTS drop
          udp sport @PUBLIC_FIREWALLED_PORTS drop
          return
        }

        # IP Sets
        ${ipv4Set "RESERVED_IPV4" LT.constants.reserved.IPv4}
        ${ipv6Set "RESERVED_IPV6" LT.constants.reserved.IPv6}
  '';

  environment.etc."nftables/flowtable.nft".text = ''
    add flowtable inet zhyi f {
      hook ingress priority filter
      devices = { ppp0, br-lan }
    }
  '';

  systemd.services.router-flowtable = {
    description = "Enable nftables flowtable fast path after interfaces are up";
    wantedBy = [ "multi-user.target" ];
    after = [
      "nftables.service"
      "systemd-networkd.service"
      "pppd-wan.service"
    ];
    wants = [ "nftables.service" ];

    partOf = [
      "nftables.service"
      "pppd-wan.service"
    ];
    path = [
      pkgs.gnugrep
      pkgs.gnused
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = flowtableScript;
      TimeoutStartSec = "150";
      Restart = "on-failure";
      RestartSec = "5";
    };
  };

  systemd.timers.router-flowtable-check = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*:0/1";
      Persistent = false;
    };
  };

  systemd.services.router-flowtable-check = {
    description = "Reassert nftables flowtable after reloads or PPPoE redial";
    after = [ "nftables.service" ];
    path = [
      pkgs.gnugrep
      pkgs.gnused
    ];
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "150";
      ExecStart = flowtableScript;
    };
  };
}
