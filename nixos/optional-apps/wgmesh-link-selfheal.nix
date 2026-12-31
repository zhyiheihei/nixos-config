{
  config,
  lib,
  LT,
  ...
}@args:
let
  mesh = import ../../helpers/fn/wg-mesh.nix { inherit lib LT; };
  inherit (import ../server-apps/bird/config/common.nix args) community;
  peers = lib.attrValues (LT.otherHostsWithTag LT.tags.server);
  gateway = host: "fe80::${toString host.index}%'wgmesh${toString host.index}'";
  neighbors = map (host: "neighbor ${gateway host} internal;") peers;
  scope = if LT.this.hasTag "public-facing" then community.NO_EXPORT else community.NO_ADVERTISE;
  routes = family: ''
    protocol static wgmesh_v${family} {
      ipv${family} {
        preference 200;
        import filter { bgp_community.add(${scope}); accept; };
        export none;
      };
      ${lib.concatMapStringsSep "\n  " (
        host:
        lib.concatMapStringsSep "\n  " (prefix: "route ${prefix} via ${gateway host} bfd;") (
          lib.intersectLists (mesh.prefixes host) host."_routes${family}"
        )
      ) peers}
    }
  '';
in
{
  options.services.bird.config = lib.mkOption {
    apply =
      text:
      if !config.lantian.wg-mesh.bfd then
        text
      else
        assert lib.assertMsg (lib.all (
          s: lib.hasInfix s text
        ) neighbors) "wgmesh: missing BIRD peer declaration";
        builtins.replaceStrings neighbors (map (
          s: "${s}\n  bfd yes;\n  graceful restart off;"
        ) neighbors) text;
  };

  config = lib.mkIf (config.lantian.wg-mesh.enable && config.services.bird.enable) {
    lantian.wg-mesh.bfd = true;
    lantian.firewall.chains.FILTER_INPUT.rules = [
      {
        priority = LT.firewallPriorities.preService;
        text = ''iifname "wgmesh*" ip6 saddr fe80::/10 ip6 hoplimit 255 udp dport ${LT.portStr.BFD} accept'';
      }
    ];
    services.bird.config = lib.mkAfter ''
      protocol bfd wgmesh_bfd {
        accept ipv6 direct;
        interface "wgmesh*" { interval 2 s; idle tx interval 5 s; multiplier 5; };
      }
      ${routes "4"}
      ${routes "6"}
    '';
  };
}
