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
  disabledModules = [
    "${self.outPath}/nixos/client-components/cups.nix"
    ../../nixos/client-apps/thunderbird.nix
    ../../nixos/client-apps/steam.nix
    ../../nixos/client-components/tlp.nix
    ../../nixos/client-apps/fcitx
  ];

  home-manager.sharedModules = [
    {
      disabledModules = [
        ../../home/client-apps/thunderbird
        ../../home/client-apps/wine.nix
        ../../home/client-apps/force-x11.nix
        ../../home/client-apps/discord.nix
        ../../home/client-apps/packages.nix
        ../../home/client-apps/dev-tools.nix
      ];
    }
    ./home-client.nix
  ];

  imports = [
    ../../nixos/client.nix
    ./fcitx.nix
    ./hardware-configuration.nix
  ];

  sops.secrets.pi-workbuddy-api-key = {
    sopsFile = LT.secret "llm-providers/workbuddy-api-key.yaml";
    key = "workbuddy-api-key";
    owner = "zhyi";
    group = "users";
    mode = "0400";
  };

  # The fork's patched firefox/librewolf are never cached, so aarch64 would
  # compile them for hours. The plain nixpkgs builds come straight from ncps.
  programs.firefox.package = lib.mkForce pkgs.firefox;

  hardware.intel-gpu-tools.enable = lib.mkForce false;
  hardware.graphics.enable32Bit = lib.mkForce false;
  hardware.graphics.extraPackages = lib.mkForce [ ];

  lantian.backup = {
    enable = true;
    resticRepos = [ "home" ];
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
