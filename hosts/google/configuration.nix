{
  lib,
  inputs,
  ...
}:
{
  imports = [
    ../../nixos/server.nix

    ./hardware-configuration.nix
    ./cliproxyapi.nix

    (inputs.secrets + "/cliproxyapi-google.nix")
  ];

  systemd.network.networks.eth0 = {
    matchConfig.Name = "eth0";
    networkConfig.DHCP = "ipv4";
  };

  lantian.nginxVhosts."google.zhyi.xin".sslCertificate = "lets-encrypt-zhyi.xin";

  zramSwap.memoryPercent = lib.mkForce 100;
  systemd.services.nix-daemon.serviceConfig = {
    Restart = "on-failure";
    RestartSec = "10s";
  };

}
