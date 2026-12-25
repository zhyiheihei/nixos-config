{
  config,
  lib,
  LT,
  ...
}:
let
  otherServerHosts = lib.filterAttrs (_: v: v.hasTag "server") LT.otherHosts;

  publicIPv4For =
    src: dst:
    if
      src.interconnect.name != null
      && src.interconnect.IPv4 != null
      && dst.interconnect.name == src.interconnect.name
      && dst.interconnect.IPv4 != null
    then
      dst.interconnect.IPv4
    else
      dst.public.IPv4;

  publicIPv6For =
    src: dst:
    if
      src.interconnect.name != null
      && src.interconnect.IPv6 != null
      && dst.interconnect.name == src.interconnect.name
      && dst.interconnect.IPv6 != null
    then
      dst.interconnect.IPv6
    else
      dst.public.IPv6;

  endpointFor =
    src: dstName: dst:
    let
      v4 = publicIPv4For src dst;
      v6 = publicIPv6For src dst;
    in
    if src.interconnect.name == "home-lan" && dstName == "greencloud-jp" then
      v6
    else if !(src.hasTag "ipv6-only") && v4 != null then
      v4
    else if src.public.IPv6 != null && v6 != null then
      v6
    else
      null;

  deadPeers = lib.filterAttrs (
    n: v: endpointFor LT.this n v == null && endpointFor v config.networking.hostName LT.this == null
  ) otherServerHosts;

  wgRoutes =
    name: v:
    [
      {
        Destination = "0.0.0.0/0";
        Table = 10000 + v.index;
      }
      {
        Destination = "::/0";
        Table = 10000 + v.index;
      }
    ]
    ++ lib.optionals (name == LT.defaultGatewayHostName && !config.services.bird.enable) (
      builtins.map (r: { Destination = r; }) (
        LT.defaultGatewayHostIPv4Routes ++ LT.defaultGatewayHostIPv6Routes
      )
    );

  ztRoutes =
    v:
    let
      i = builtins.toString v.index;
    in
    [
      {
        Destination = "198.18.0.${i}/32";
        Scope = "link";
      }
      {
        Destination = "fdd8:1938:4e88::${i}/128";
        Scope = "link";
      }
    ]
    ++
      builtins.map
        (r: {
          Destination = r;
          Gateway = if lib.hasInfix ":" r then "fdd8:1938:4e88::${i}" else "198.18.0.${i}";
        })
        (
          builtins.filter (
            r: !(lib.hasPrefix "198.18.0." r) && !(lib.hasPrefix "fdd8:1938:4e88::" r)
          ) v._routes
        );
in
{
  systemd.network.networks =
    lib.mapAttrs' (
      name: v:
      lib.nameValuePair "wgmesh${builtins.toString v.index}" {
        routes = lib.mkForce (wgRoutes name v);
      }
    ) deadPeers
    // lib.optionalAttrs (deadPeers != { }) {
      "99-zerotier".routes = lib.mkAfter (lib.concatMap ztRoutes (builtins.attrValues deadPeers));
    };
}
