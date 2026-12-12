{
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

  boot.kernelParams = [
    "console=ttyS0,115200"
    "console=tty0"
  ];

  systemd.network.networks.eth0 = {
    matchConfig.Name = "eth0";
    networkConfig.DHCP = "ipv4";
  };

  lantian.nginxVhosts."google.zhyi.xin".sslCertificate = "lets-encrypt-zhyi.xin";

  systemd.services.nix-daemon.serviceConfig = {
    Restart = "on-failure";
    RestartSec = "10s";
  };

}
