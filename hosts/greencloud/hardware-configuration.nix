_: {
  imports = [
    ../../nixos/hardware/qemu.nix
  ];

  boot.loader.grub.device = "/dev/vda";

  fileSystems."/nix" = {
    device = "/dev/vda3";
    fsType = "btrfs";
    neededForBoot = true;
    options = [
      "compress-force=zstd"
      "autodefrag"
      "nosuid"
      "nodev"
    ];
  };

  fileSystems."/boot" = {
    device = "/dev/vda2";
    fsType = "ext4";
    options = [
      "nosuid"
      "nodev"
      "noexec"
    ];
  };

  swapDevices = [
    {
      device = "/dev/vda4";
      randomEncryption.enable = true;
    }
  ];
}
