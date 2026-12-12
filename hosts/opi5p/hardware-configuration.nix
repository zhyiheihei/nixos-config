{ ... }:
{
  imports = [
    ../../nixos/hardware/orangepi-5-plus
    ../../nixos/hardware/rockchip
  ];

  swapDevices = [
    {
      device = "/dev/nvme0n1p3";
      randomEncryption.enable = true;
    }
  ];
}
