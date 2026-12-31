{ lib, LT }:
let
  slots = {
    "113" = 0;
    "117" = 1;
    "119" = 2;
    "120" = 3;
    "122" = 4;
    "128" = 5;
    "129" = 6;
    "130" = 7;
    "131" = 8;
    "132" = 9;
    "133" = 10;
    "134" = 11;
  };
  pairCount = n: builtins.div (n * (n - 1)) 2;
  slot =
    name:
    slots.${toString LT.hosts.${name}.index} or (throw "wgmesh: append a permanent slot for ${name}");
in
{
  portForPair =
    a: b:
    let
      lo = lib.min (slot a) (slot b);
      hi = lib.max (slot a) (slot b);
      legacyWidth = 12;
      offset =
        if hi < legacyWidth then lo * legacyWidth + hi else pairCount legacyWidth + pairCount hi + lo;
      port = LT.port.WGMesh.Start + offset;
    in
    assert lib.assertMsg (lo != hi && port <= LT.port.WGMesh.End) "wgmesh: invalid pair ${a} / ${b}";
    port;

  prefixes =
    host: with host.ltnet; [
      "${IPv4}/32"
      "${IPv4Prefix}.0/24"
      "${IPv4PrefixAlt}.0/24"
      "${IPv6Prefix}::/64"
    ];
}
