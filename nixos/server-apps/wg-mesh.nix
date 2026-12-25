{
  LT,
  lib,
  config,
  inputs,
  ...
}:
let
  wg-pubkey = import (inputs.secrets + "/wg-pubkey.nix");
  targetHosts = lib.filterAttrs (n: v: v.hasTag "server") LT.otherHosts;
  homeLanServerHosts = lib.filterAttrs (
    n: v: v.hasTag "server" && v.interconnect.name == "home-lan"
  ) LT.otherHosts;
  outsideHomeLanOverrides = lib.optionalAttrs (
    LT.this.interconnect.name == null && LT.this.public.IPv4 == null && LT.this.public.IPv6 == null
  ) (lib.genAttrs (lib.attrNames homeLanServerHosts) (_: "home-ddns.zhyi.xin"));

  wgEndpointOverrides =
    lib.optionalAttrs (LT.this.interconnect.name == "home-lan") (
      lib.filterAttrs (_: v: v != null) {
        greencloud-jp = LT.publicIPv6For "greencloud-jp";
      }
    )
    // outsideHomeLanOverrides;
  wgEndpointFor =
    name: host:
    if builtins.hasAttr name wgEndpointOverrides then
      wgEndpointOverrides.${name}
    else if !(LT.this.hasTag "ipv6-only") && LT.publicIPv4For name != null then
      LT.publicIPv4For name
    else if LT.this.public.IPv6 != null && LT.publicIPv6For name != null then
      LT.publicIPv6For name
    else
      null;
  mkEndpoint =
    addr: port:
    if lib.hasInfix ":" addr then "[${addr}]:${toString port}" else "${addr}:${toString port}";
  meshHostNames = lib.sort (a: b: LT.hosts.${a}.index < LT.hosts.${b}.index) (
    lib.attrNames (LT.hostsWithTag "server")
  );
  meshHostCount = builtins.length meshHostNames;
  meshOrdinals = lib.listToAttrs (
    lib.imap0 (i: n: {
      name = n;
      value = i;
    }) meshHostNames
  );
  wgPortForPair =
    a: b:
    let
      oa = meshOrdinals.${a};
      ob = meshOrdinals.${b};
    in
    LT.port.WGMesh.Start + (if oa < ob then oa * meshHostCount + ob else ob * meshHostCount + oa);
in
{
  options.lantian.wg-mesh.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Join the WireGuard server mesh. A host that has no stable public
      endpoint and no per-host key in the secrets repository (a pocket router
      on a cellular link) turns this off.
    '';
  };

  config = lib.mkIf config.lantian.wg-mesh.enable {
    boot.availableKernelModules = [ "wireguard" ];

    sops.secrets.wg-priv = {
      sopsFile = LT.secret "per-host/wg-priv/${config.networking.hostName}.yaml";
      group = "systemd-network";
      mode = "0660";
      reloadUnits = [ "systemd-networkd.service" ];
    };

    systemd.network.netdevs = lib.mapAttrs' (
      n: v:
      let
        wgEndpoint = wgEndpointFor n v;
      in
      lib.nameValuePair "wgmesh${builtins.toString v.index}" {
        netdevConfig = {
          Name = "wgmesh${builtins.toString v.index}";
          Kind = "wireguard";
        };
        wireguardConfig = {
          PrivateKeyFile = config.sops.secrets.wg-priv.path;
          ListenPort = wgPortForPair config.networking.hostName n;
        };
        wireguardPeers = [
          (
            {
              AllowedIPs = [
                "0.0.0.0/0"
                "::/0"
              ];
              PublicKey = wg-pubkey."${n}";
              PersistentKeepalive = 15;
            }
            // lib.optionalAttrs (wgEndpoint != null) {
              Endpoint = mkEndpoint wgEndpoint (wgPortForPair config.networking.hostName n);
            }
          )
        ];
      }
    ) targetHosts;

    systemd.network.networks = lib.mapAttrs' (
      n: v:
      lib.nameValuePair "wgmesh${builtins.toString v.index}" {
        matchConfig = {
          Name = "wgmesh${builtins.toString v.index}";
          Kind = "wireguard";
        };

        address = [
          "fe80::${builtins.toString LT.this.index}/64"
        ]
        ++ lib.optionals (LT.this.ltnet.IPv4 != null) [ (LT.this.ltnet.IPv4 + "/32") ]
        ++ lib.optionals (LT.this.ltnet.IPv6 != null) [ (LT.this.ltnet.IPv6 + "/128") ];

        linkConfig.MTUBytes = 1400;
        networkConfig = {
          LinkLocalAddressing = "no";
        };
        routes = [
          {
            Destination = "0.0.0.0/0";
            Table = 10000 + v.index;
          }
          {
            Destination = "::/0";
            Table = 10000 + v.index;
          }
        ]
        ++ builtins.map (r: { Destination = r; }) v._routes
        ++ lib.optionals (n == LT.defaultGatewayHostName && !config.services.bird.enable) (
          # If BIRD is enabled then BGP handle these routes
          builtins.map (r: { Destination = r; }) (
            LT.defaultGatewayHostIPv4Routes ++ LT.defaultGatewayHostIPv6Routes
          )
        );
      }
    ) targetHosts;

    services.prometheus.exporters.wireguard = {
      enable = true;
      listenAddress = LT.this.ltnet.IPv4;
      port = LT.port.Prometheus.WireGuardExporter;
      latestHandshakeDelay = true;
    };

    systemd.services."prometheus-wireguard-exporter".serviceConfig = {
      RestartSec = "5s";
      # wg show runs over a netlink socket and needs NET_ADMIN to read dumps
      AmbientCapabilities = [ "CAP_NET_ADMIN" ];
      CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
        "AF_INET6"
        "AF_NETLINK"
      ];
    };

    # WireGuard mesh tunnels terminate on this host's public IP at a
    # per-pair port derived from the two host indices, so open exactly the
    # ports this host binds.
    lantian.firewall.zones = {
      LTNET.tcpPorts."${LT.portStr.Prometheus.WireGuardExporter}".type = "local";
      WAN.udpPorts =
        lib.genAttrs
          (map (n: builtins.toString (wgPortForPair config.networking.hostName n)) (
            builtins.attrNames targetHosts
          ))
          (_: {
            type = "local";
          });
    };

    lantian.harden.prometheus-wireguard-exporter = {
      enable = true;
      enableTripwire = true;
    };
  };
}
