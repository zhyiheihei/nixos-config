{
  lib,
  LT,
  inputs,
  pkgs,
  tbKernel,
  ...
}:
{
  disabledModules = [ "${inputs.srvos}/nixos/mixins/terminfo.nix" ];

  imports = [
    ../../nixos/minimal.nix
    ./hardware-configuration.nix
  ];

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

  hardware.wirelessRegulatoryDatabase = true;
  networking.networkmanager = {
    enable = true;
    wifi = {
      backend = "iwd";
      powersave = true;
    };
    settings.main.rc-manager = "resolvconf";
  };
  systemd.services.NetworkManager-wait-online.enable = false;
  users.users.zhyi.extraGroups = [ "networkmanager" ];
  lantian.preservation.directories = [
    {
      directory = "/etc/NetworkManager/system-connections";
      mode = "0700";
    }
  ];

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };
  services.upower.enable = true;
  stylix.autoEnable = lib.mkForce false;
  system.disableInstallerTools = lib.mkForce true;
  location.provider = lib.mkForce "manual";
  services.geoclue2.enable = lib.mkForce false;
  tb321fu.hardware.camera.enable = lib.mkForce false;

  documentation = {
    enable = lib.mkForce false;
    man.enable = lib.mkForce false;
    doc.enable = lib.mkForce false;
    info.enable = lib.mkForce false;
    nixos.enable = lib.mkForce false;
  };
}
