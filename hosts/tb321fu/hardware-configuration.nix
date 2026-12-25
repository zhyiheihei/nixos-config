{ inputs, ... }:
{
  imports = [
    inputs.tb321fu-nixos.nixosModules.tb321fu
  ];
}
