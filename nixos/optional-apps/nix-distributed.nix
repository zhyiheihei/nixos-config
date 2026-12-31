{
  lib,
  LT,
  config,
  pkgs,
  ...
}:
let
  mkBuildMachine =
    n: v:
    let
      isLocal = n == config.networking.hostName;
      gccarchFeatures =
        lib.optionals (v.system == "x86_64-linux") [ "gccarch-x86-64" ]
        ++ lib.optionals (v.x86ArchLevel != null && v.x86ArchLevel >= 2) [ "gccarch-x86-64-v2" ]
        ++ lib.optionals (v.x86ArchLevel != null && v.x86ArchLevel >= 3) [ "gccarch-x86-64-v3" ]
        ++ lib.optionals (v.x86ArchLevel != null && v.x86ArchLevel >= 4) [ "gccarch-x86-64-v4" ];
      crossKernelFeatures = lib.optionals (v.system == "x86_64-linux") [ "aarch64-cross" ];
    in
    assert v.cpuThreads > 0;
    if isLocal then
      [ ]
    else
      [
        {
          inherit (v) system;
          hostName = "${n}.zhyi.xin";
          maxJobs = v.cpuThreads;
          protocol = "ssh-ng";
          speedFactor = v.cpuThreads;
          sshKey = config.sops.secrets.nix-ssh-privkey.path;
          sshUser = "nix-ssh";
          supportedFeatures = gccarchFeatures ++ crossKernelFeatures;
          mandatoryFeatures = [ ];
        }
      ]
      ++ lib.optionals (v.cpuThreads >= 8) [
        {
          inherit (v) system;
          hostName = "${n}.zhyi.xin";
          maxJobs = 1;
          protocol = "ssh-ng";
          speedFactor = v.cpuThreads;
          sshKey = config.sops.secrets.nix-ssh-privkey.path;
          sshUser = "nix-ssh";
          supportedFeatures = [ "big-parallel" ] ++ gccarchFeatures ++ crossKernelFeatures;
          mandatoryFeatures = [ "big-parallel" ];
        }
      ];
in
{
  sops.secrets.nix-ssh-privkey.sopsFile = LT.secret "nix-client.yaml";

  nix = {
    distributedBuilds = true;
    buildMachines =
      lib.flatten (
        lib.filter (v: v != null) (
          lib.mapAttrsToList mkBuildMachine (
            lib.filterAttrs (n: v: v.hasTag LT.tags.nix-builder && !v.hasTag LT.tags.client) LT.otherHosts
          )
        )
      );
  };

  environment.systemPackages = [
    (pkgs.writeShellScriptBin "nix-remote-build-off" ''
      sudo rm -f /etc/nix/machines
    '')
    (pkgs.writeShellScriptBin "nix-remote-build-on" ''
      sudo ln -s ${config.environment.etc."nix/machines".source} /etc/nix/machines
    '')
  ];
}
