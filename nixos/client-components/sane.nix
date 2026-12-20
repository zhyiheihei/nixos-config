{ pkgs, ... }:
{
  environment.systemPackages = [ pkgs.simple-scan ];

  hardware.sane = {
    enable = true;
    extraBackends = [ pkgs.sane-airscan ];
  };
}
