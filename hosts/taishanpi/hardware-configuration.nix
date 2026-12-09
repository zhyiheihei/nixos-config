{ inputs, ... }:
{
  imports = [
    inputs.taishanpi-nixos.nixosModules.taishanpi
  ];
}
