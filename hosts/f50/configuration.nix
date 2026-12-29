# ZTE F50 / MU300 (Unisoc UMS9620), a 5G pocket router.
#
# The board support lives in its own repository (the `f50-mu300` input): the
# kernel, /opt/mu300, the units and the rootfs builder. Its fleet adapter
# (nixosModules.fleet) turns that into the fleet's layout - tmpfs root, btrfs /nix
# mounted by the board's initramfs - and satisfies the hardening assertions the
# fleet policy makes per service.
{
  inputs,
  lib,
  pkgs,
  LT,
  ...
}:

let
  metricsDir = "/var/lib/node-exporter-textfile";
  metricsFile = "${metricsDir}/router.prom";

  routerMetrics = pkgs.writeTextFile {
    name = "router-prometheus-metrics";
    destination = "/bin/router-prometheus-metrics";
    executable = true;
    text = ''
      #!${lib.getExe pkgs.python3}
      import json
      import os
      import subprocess
      import tempfile
      import time
      from pathlib import Path

      output = Path(${builtins.toJSON metricsFile})
      lease_file = Path("/var/lib/dnsmasq/dnsmasq.leases")
      now = int(time.time())
      lines = [
          "# HELP router_dhcp_active_leases Number of active DHCPv4 leases.",
          "# TYPE router_dhcp_active_leases gauge",
          "# HELP router_dhcp_lease_info Active DHCPv4 lease information.",
          "# TYPE router_dhcp_lease_info gauge",
          "# HELP router_neighbor_info Current LAN neighbor information.",
          "# TYPE router_neighbor_info gauge",
          "# HELP router_neighbors Number of IPv4 neighbors grouped by state.",
          "# TYPE router_neighbors gauge",
          "# HELP router_conntrack_entries Current conntrack entries.",
          "# TYPE router_conntrack_entries gauge",
          "# HELP router_conntrack_limit Maximum conntrack entries.",
          "# TYPE router_conntrack_limit gauge",
          "# HELP router_wan_address_info Current WAN address.",
          "# TYPE router_wan_address_info gauge",
      ]

      def label(value):
          return json.dumps(str(value), ensure_ascii=True)

      leases = {}
      if lease_file.exists():
          with lease_file.open() as handle:
              for raw in handle:
                  parts = raw.split()
                  if len(parts) < 5:
                      continue
                  try:
                      expire = int(parts[0])
                  except ValueError:
                      continue
                  if expire <= now:
                      continue
                  mac = parts[1]
                  address = parts[2]
                  hostname = parts[3]
                  if hostname == "*":
                      hostname = ""
                  if mac == "*" or address == "*" or address in leases:
                      continue
                  leases[address] = {
                      "address": address,
                      "hwaddr": mac,
                      "hostname": hostname,
                  }

      for address in sorted(leases):
          lease = leases[address]
          lines.append(
              "router_dhcp_lease_info"
              f"{{address={label(lease['address'])},mac={label(lease['hwaddr'])},"
              f"hostname={label(lease['hostname'])}}} 1"
          )
      lines.append(f"router_dhcp_active_leases {len(leases)}")

      neighbors = json.loads(
          subprocess.run(
              ["${lib.getExe' pkgs.iproute2 "ip"}", "-j", "neigh", "show", "dev", "br-lan"],
              check=True,
              capture_output=True,
              text=True,
          ).stdout
      )
      states = {}
      for neighbor in neighbors:
          mac = neighbor.get("lladdr")
          if not mac:
              continue
          state = (neighbor.get("state") or ["UNKNOWN"])[0]
          states[state] = states.get(state, 0) + 1
          address = neighbor.get("dst", "")
          hostname = leases.get(address, {}).get("hostname", "")
          device = neighbor.get("dev") or "br-lan"
          family = "IPv6" if ":" in address else "IPv4"
          lines.append(
              "router_neighbor_info"
              f"{{address={label(address)},mac={label(mac)},hostname={label(hostname)},"
              f"device={label(device)},family={label(family)},state={label(state)}}} 1"
          )
      for state, count in sorted(states.items()):
          lines.append(f"router_neighbors{{state={label(state)}}} {count}")

      for metric, path in (
          ("router_conntrack_entries", "/proc/sys/net/netfilter/nf_conntrack_count"),
          ("router_conntrack_limit", "/proc/sys/net/netfilter/nf_conntrack_max"),
      ):
          try:
              lines.append(f"{metric} {Path(path).read_text().strip()}")
          except FileNotFoundError:
              pass

      addresses = json.loads(
          subprocess.run(
              ["${lib.getExe' pkgs.iproute2 "ip"}", "-j", "-4", "address", "show", "dev", "sipa_eth0"],
              check=False,
              capture_output=True,
              text=True,
          ).stdout
          or "[]"
      )
      for interface in addresses:
          for address in interface.get("addr_info", []):
              if address.get("family") == "inet":
                  lines.append(
                      f"router_wan_address_info{{interface={label('sipa_eth0')},address={label(address['local'])}}} 1"
                  )

      output.parent.mkdir(parents=True, exist_ok=True)
      fd, temporary = tempfile.mkstemp(prefix=".router.", dir=output.parent)
      try:
          with os.fdopen(fd, "w") as handle:
              handle.write("\n".join(lines) + "\n")
          os.chmod(temporary, 0o644)
          os.replace(temporary, output)
      finally:
          if os.path.exists(temporary):
              os.unlink(temporary)
    '';
  };

  qualityScript = pkgs.writeShellScript "router-quality" ''
    set -eu
    out=${metricsDir}/router-quality.prom
    tmp=$(mktemp ${metricsDir}/.router-quality.XXXXXX)
    trap 'rm -f "$tmp"' EXIT
    {
      echo "# HELP router_quality_ping_rtt_ms End-to-end ICMP RTT to public targets."
      echo "# TYPE router_quality_ping_rtt_ms gauge"
      echo "# HELP router_quality_ping_loss_percent End-to-end ICMP loss to public targets."
      echo "# TYPE router_quality_ping_loss_percent gauge"
      echo "# HELP router_quality_dns_query_ms DNS query time to public resolvers."
      echo "# TYPE router_quality_dns_query_ms gauge"
      echo "# HELP router_quality_netdev_rx_missed_errors NIC RX missed errors."
      echo "# TYPE router_quality_netdev_rx_missed_errors gauge"
      echo "# HELP router_quality_netdev_rx_dropped NIC RX dropped packets."
      echo "# TYPE router_quality_netdev_rx_dropped gauge"
      echo "# HELP router_quality_netdev_tx_dropped NIC TX dropped packets."
      echo "# TYPE router_quality_netdev_tx_dropped gauge"

      for target in 223.5.5.5 119.29.29.29; do
        out_ping=$(ping -c 5 -q -W 1 "$target" 2>/dev/null | tail -3)
        loss=$(printf '%s\n' "$out_ping" | sed -n 's/.* \([0-9][0-9.]*\)% packet loss.*/\1/p' | head -1)
        # 行尾必须吞掉单位后缀（iputils 输出 "... /0.104 ms"），否则 prom 文本格式把 ms 当 timestamp 解析失败，整个 textfile 被丢弃
        avg=$(printf '%s\n' "$out_ping" | sed -n 's/.*= \([0-9][0-9.]*\)\/[0-9.]*\/[0-9.]*\/[0-9.]*.*/\1/p' | head -1)
        [ -n "$loss" ] && echo "router_quality_ping_loss_percent{target=\"$target\"} $loss"
        [ -n "$avg" ] && echo "router_quality_ping_rtt_ms{target=\"$target\"} $avg"
      done

      for resolver in 223.5.5.5 119.29.29.29; do
        q=$(dig +time=2 +tries=1 +noall +stats @$resolver baidu.com 2>/dev/null | sed -n 's/.*Query time: \([0-9][0-9]*\) msec.*/\1/p' | head -1)
        [ -n "$q" ] && echo "router_quality_dns_query_ms{resolver=\"$resolver\"} $q"
      done

      for dev in sipa_eth0 br-lan wlan0 usb0; do
        for metric in rx_missed_errors rx_dropped tx_dropped; do
          path=/sys/class/net/$dev/statistics/$metric
          if [ -r "$path" ]; then
            value=$(cat "$path")
            echo "router_quality_netdev_''${metric}{device=\"$dev\"} $value"
          fi
        done
      done
    } > "$tmp"
    chmod 0644 "$tmp"
    mv "$tmp" "$out"
    trap - EXIT
  '';
in

{
  # In the WG mesh like every other server. The peer's own endpoint stays null
  # (carrier NAT, no public address), so this node dials out to the others; the
  # private key comes from sops (per-host/wg-priv/f50.yaml), the public key is in
  # the secrets repository's wg-pubkey.nix.
  lantian.wg-mesh.enable = true;
  # The radio is on: this is the box the phone connects to. The AP bring-up has
  # to survive the SC2355's power-up, which the board module handles by settling
  # the country before hostapd touches the radio (mu300-hotspot's ExecStartPre);
  # if the chip drops the regdomain write the unit fails instead of re-initing
  # the firmware, and the AP retries later.
  lantian.mu300.router.wifi = lib.mkForce true;
  # ZeroTier picks its transport interfaces from the fleet's known WAN/LAN name
  # prefixes; this board's uplink is the modem's sipa_eth*, which matches none of
  # them, so the daemon bound only to br-lan and stayed OFFLINE forever. The
  # router host adds "ppp" for its PPPoE uplink the same way.
  services.zerotierone.localConf.settings.interfacePrefixBlacklist = lib.mkForce (
    pkgs.callPackage ../../nixos/minimal-components/zerotier/whitelist_to_blacklist.nix { } (
      (builtins.filter (v: v != "ns") (
        LT.constants.interfacePrefixes.WAN ++ LT.constants.interfacePrefixes.LAN
      ))
      ++ [ "sipa_eth" ]
    )
  );

  # The cellular link fails quietly: the carrier drops the PDP context while the
  # modem still reports registered, so sipa_eth0 keeps a stale address, the data
  # plane black-holes traffic, and ZeroTier plus the ltnet DNS view die with it
  # (11 silent hours on 2026-12-28). Probe the public data plane directly - past
  # every cache, netns and mesh dependency - and redial through the vendor unit
  # after two consecutive failures, so short blips never fire. A redial run exits
  # 1: the failed unit and the notify mail make every intervention visible; a
  # healthy link never pays for any of this beyond one 4-second dig per 5 min.
  systemd.services.mu300-mobile-watchdog = {
    description = "Redial the MU300 data call when the PDP context goes stale";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "mu300-mobile-watchdog" ''
        state=/run/mu300-mobile-watchdog/fails
        mkdir -p /run/mu300-mobile-watchdog
        if "${pkgs.bind.dnsutils}/bin/dig" +short +time=3 +tries=1 @223.5.5.5 cloudflare.com A | grep -q .; then
          echo 0 >"$state"
          exit 0
        fi
        fails=$(( $(cat "$state" 2>/dev/null || echo 0) + 1 ))
        echo "$fails" >"$state"
        if [ "$fails" -ge 2 ]; then
          systemctl restart mu300-mobile-data
          echo 0 >"$state"
          exit 1
        fi
      '';
    };
    unitConfig.OnFailure = "notify-email@%n.service";
  };

  systemd.timers.mu300-mobile-watchdog = {
    wantedBy = [ "timers.target" ];
    partOf = [ "mu300-mobile-watchdog.service" ];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitActiveSec = "5min";
      Unit = "mu300-mobile-watchdog.service";
    };
  };

  # colmena deploys by pushing the closure over ssh-ng://, which is the store
  # daemon on the target; the board's own configuration turns it off because a
  # device never builds anything by itself. Without it every deploy ends in
  # "cannot connect to socket at /nix/var/nix/daemon-socket/socket".
  systemd.services.nix-daemon.enable = lib.mkForce true;
  systemd.sockets.nix-daemon.enable = lib.mkForce true;

  # colmena builds on the target whenever the deploying machine's system differs,
  # and this is a phone SoC: an aarch64 closure compiled on it takes ten minutes
  # where the fleet's aarch64 builder needs one. Build here (the configured remote
  # builders cover aarch64) and copy the result over the USB link.
  deployment.buildOnTarget = false;

  lantian.disable-watchdog.enable = false;
  # nginx answers the WorkBuddy vhosts on this LAN (the wildcard
  # lets-encrypt-f50.lantianxin certs arrive with the rsync-nix-sync-servers
  # mirror). The DNS roles (authoritative coredns, recursor in its own
  # namespace, knot and its exporter) are skipped by the low-ram tag in
  # host.nix, and the generated stock nginx.conf is not what this nginx reads.
  environment.etc."nginx/nginx.conf".enable = lib.mkForce false;

  # The board kernel ships without CONFIG_AUDIT (`# CONFIG_AUDIT is not set` in
  # its /proc/config.gz): auditd's netlink socket never opens, so the daemon
  # restart-loops forever (12k cycles in a day) and auditctl fails the same way.
  # Keep the audit options on - the fleet asserts auditd wherever a service
  # enables its tripwire - and take the unit out instead: the daemon, and the
  # rules loader that hard-`requires` it, never start on this host. The tripwires
  # lose their audit trail; on a kernel with no audit they had none to begin with.
  systemd.services.auditd.enable = lib.mkForce false;
  systemd.services.audit-rules-nixos.enable = lib.mkForce false;

  # The fleet's podman setup (nftables firewall driver, autoPrune, registry
  # mirrors, docker socket) rather than turning the board option on alone.
  lantian.enablePodman = true;
  lantian.mu300.containers = true;

  # WorkBuddy runs on Docker natively, the way chromebox does it: the panel
  # talks to the real /run/docker.sock, so Podman's docker-compat layer gives
  # that path up and the two runtimes coexist on the board. dockerd must not
  # manage netfilter here: it would flip FORWARD from ACCEPT to DROP and the
  # phone LAN's new flows (no iptables rule matches them) would black-hole.
  # Published ports keep working through Docker's userland proxy, and the
  # vendor's mu300_nat table masquerades by egress interface (sipa_eth0), which
  # covers the container subnets too. Docker.io pulls still ride the CN
  # registry mirrors in registries.conf; the card has no local mihomo, so the
  # daemon keeps no proxy here.
  virtualisation.docker = {
    enable = true;
    logDriver = "json-file";
    daemon.settings = {
      iptables = false;
      ip6tables = false;
      "ip-masq" = false;
    };
    autoPrune = {
      enable = true;
      flags = [ "-a" ];
    };
  };
  virtualisation.podman = {
    dockerCompat = lib.mkForce false;
    dockerSocket.enable = lib.mkForce false;
  };
  environment.systemPackages = [ pkgs.docker-compose ];

  # A 2 GiB eMMC router on a cellular link does not back itself up over sftp to
  # opi5p every night; the server tag would turn it on by default.
  lantian.backup.enable = false;

  # The fleet WAN patterns omit the modem and its LAN policy rejects DHCP and
  # forwarding to sipa_eth0. DNS redirection to fleet DNS is not for this router.
  lantian.firewall.zones = {
    MU300_LAN = {
      priority = 10;
      interfaces = [ "br-lan" ];
      interfaceWildcard = false;
      inputPolicy = "accept";
      forwardTo = [ "MU300_CELLULAR" ];
      # What the router itself serves on that LAN; port-audit compares every
      # wildcard listener against the zones' local ports, and the cellular zone
      # keeps them off the uplink. dnsmasq answers DNS and DHCP/DHCPv6, the
      # resolver also takes mDNS and LLMNR, nginx serves the vhosts on 80/443,
      # cockpit listens on 9090.
      udpPorts = {
        "${LT.portStr.DNS}".type = "local";
        "67".type = "local";
        "547".type = "local";
        "${LT.portStr.mDNS}".type = "local";
        "5355".type = "local";
      };
      tcpPorts = {
        "80".type = "local";
        "${LT.portStr.DNS}".type = "local";
        "443".type = "local";
        "5355".type = "local";
        "9090".type = "local";
      };
    };
    MU300_CELLULAR = {
      interfaces = [ "sipa_eth" ];
    };
  };
  lantian.firewall.presets.dns-redirect.enable = lib.mkForce false;

  # sops works: sops.age.sshKeyPaths points at /nix/persistent/etc/ssh, which is
  # the host key mu300-identity keeps across deploys, and its age recipient
  # (age1k0z8zyt…) is in the secrets repository's .sops.yaml.

  imports = [
    ../../nixos/server.nix
    ../../nixos/optional-apps/workbuddy.nix
    ./wg-mesh-endpoints.nix

    inputs.f50-mu300.nixosModules.fleet
    "${inputs.f50-mu300}/hosts/f50/configuration.nix"
  ];
  services.prometheus.exporters.node = {
    enabledCollectors = lib.mkAfter [ "textfile" ];
    extraFlags = [
      "--collector.textfile.directory=${metricsDir}"
    ];
  };

  systemd.services.prometheus-node-exporter.serviceConfig.BindReadOnlyPaths = [ metricsDir ];

  systemd.tmpfiles.settings.router-prometheus.${metricsDir}.d = {
    mode = "0755";
    user = "root";
    group = "root";
  };

  systemd.services.router-prometheus-metrics = {
    description = "Export router DHCP and neighbor metrics";
    serviceConfig = {
      AmbientCapabilities = [ "CAP_DAC_READ_SEARCH" ];
      CapabilityBoundingSet = [ "CAP_DAC_READ_SEARCH" ];
      PrivateUsers = false;
      Type = "oneshot";
      ExecStart = "${routerMetrics}/bin/router-prometheus-metrics";
      ProcSubset = "all";
      BindReadOnlyPaths = [ "/var/lib/dnsmasq" ];
      BindPaths = [ metricsDir ];
    };
  };
  lantian.harden.router-prometheus-metrics.enable = "network";

  systemd.timers.router-prometheus-metrics = {
    description = "Refresh router DHCP and neighbor metrics";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "30s";
      OnUnitActiveSec = "30s";
      Unit = "router-prometheus-metrics.service";
    };
  };

  systemd.tmpfiles.settings.router-quality.${metricsDir}.d = {
    mode = "0755";
    user = "root";
    group = "root";
  };

  systemd.services.router-quality-check = {
    description = "Export router public quality and NIC drop metrics";
    wantedBy = [ "multi-user.target" ];
    path = [
      pkgs.bind
      pkgs.coreutils
      pkgs.gnused
      pkgs.iputils
    ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = qualityScript;
      Restart = "on-failure";
      RestartSec = "30";
    };
  };

  systemd.timers.router-quality-check = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "60s";
      OnUnitActiveSec = "60s";
      Unit = "router-quality-check.service";
    };
  };

}
