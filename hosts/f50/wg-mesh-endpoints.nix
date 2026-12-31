{
  config,
  inputs,
  lib,
  LT,
  pkgs,
  ...
}:
let
  wg-pubkey = import (inputs.secrets + "/wg-pubkey.nix");
  mesh = import ../../helpers/fn/wg-mesh.nix { inherit lib LT; };
  homeLanServers = lib.filterAttrs (
    n: v: v.hasTag "server" && v.interconnect.name == "home-lan"
  ) LT.otherHosts;
  endpoints = lib.mapAttrs' (
    name: host:
    lib.nameValuePair "wgmesh${toString host.index}" {
      PublicKey = wg-pubkey.${name};
      Endpoint = "home-ddns.zhyi.xin:${toString (mesh.portForPair config.networking.hostName name)}";
    }
  ) homeLanServers;
in
{
  systemd.network.netdevs = lib.mapAttrs (_: peer: {
    wireguardPeers = lib.mkForce [
      (
        peer
        // {
          AllowedIPs = [
            "0.0.0.0/0"
            "::/0"
          ];
          PersistentKeepalive = 15;
        }
      )
    ];
  }) endpoints;

  systemd.services.wgmesh-refresh-ddns = {
    description = "Refresh stale WireGuard endpoints behind home DDNS";
    after = [ "network-online.target" ];
    path = [ pkgs.wireguard-tools ];
    environment.WG_ENDPOINT_RESOLUTION_RETRIES = "1";
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "45s";
      CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
      NoNewPrivileges = true;
    };
    script = ''
      refresh() {
        local peer last
        read -r peer last < <(wg show "$1" latest-handshakes) || return 1
        (( EPOCHSECONDS - last > 180 )) || return 0
        wg set "$1" peer "$peer" endpoint "$2"
      }
      result=0
      ${lib.concatMapAttrsStringSep "\n" (
        iface: peer: "refresh ${iface} ${lib.escapeShellArg peer.Endpoint} || result=1"
      ) endpoints}
      exit "$result"
    '';
  };

  systemd.timers.wgmesh-refresh-ddns = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "3min";
      OnUnitInactiveSec = "1min";
      AccuracySec = "5s";
    };
  };
}
