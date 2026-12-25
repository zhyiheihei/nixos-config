{
  lib,
  LT,
  inputs,
  self,
  pkgs,
  tbKernel,
  ...
}:
{
  disabledModules = [ "${self.outPath}/nixos/client-components/cups.nix" ];

  imports = [
    ../../nixos/client.nix
    ./hardware-configuration.nix
  ];

  sops.secrets.pi-workbuddy-api-key = {
    sopsFile = LT.secret "llm-providers/workbuddy-api-key.yaml";
    key = "workbuddy-api-key";
    owner = "zhyi";
    group = "users";
    mode = "0400";
  };

  lantian.kernel = lib.mkForce tbKernel;
  boot.kernelPackages = lib.mkForce (pkgs.linuxPackagesFor tbKernel);
  boot.extraModulePackages = lib.mkForce [ ];
  boot.kernelModules = lib.mkForce [ ];
  fileSystems."/run/nullfs".enable = lib.mkForce false;

  fileSystems."/boot" = lib.mkOverride 40 {
    device = "/dev/disk/by-partlabel/super";
    fsType = "vfat";
    neededForBoot = true;
    options = [
      "fmask=0077"
      "dmask=0077"
      "nosuid"
      "nodev"
      "noexec"
    ];
  };

  fileSystems."/nix/persistent" = {
    device = "/dev/disk/by-partlabel/userdata";
    fsType = "btrfs";
    neededForBoot = true;
    options = [
      "subvol=persistent"
      "compress=zstd:3"
      "noatime"
    ];
  };

  nix.settings.substituters = lib.mkOverride 40 [
    "file://${inputs.tb321fu-nixos}/prebuilt/kernel"
    "http://192.168.0.56:${LT.portStr.Ncps}"
  ];

  services.upower.enable = true;
}
