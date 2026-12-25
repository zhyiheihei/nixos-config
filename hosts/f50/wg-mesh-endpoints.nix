{
  config,
  inputs,
  lib,
  LT,
  ...
}:
let
  wg-pubkey = import (inputs.secrets + "/wg-pubkey.nix");
  homeLanServers = lib.filterAttrs (
    n: v: v.hasTag "server" && v.interconnect.name == "home-lan"
  ) LT.otherHosts;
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
  systemd.network.netdevs = lib.mapAttrs' (
    n: v:
    lib.nameValuePair "wgmesh${builtins.toString v.index}" {
      wireguardPeers = lib.mkForce [
        {
          AllowedIPs = [
            "0.0.0.0/0"
            "::/0"
          ];
          PublicKey = wg-pubkey.${n};
          PersistentKeepalive = 15;
          Endpoint = "home-ddns.zhyi.xin:${builtins.toString (wgPortForPair config.networking.hostName n)}";
        }
      ];
    }
  ) homeLanServers;
}
