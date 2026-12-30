{
  inputs,
  ...
}:
{
  imports = [
    ../../nixos/server.nix
    ../../nixos/optional-apps/wgmesh-link-selfheal.nix

    ./hardware-configuration.nix

    "${inputs.secrets}/nixos-hidden-module/aacd9f37de95f98d"

    ../../nixos/optional-apps/cliproxyapi.nix
    (inputs.secrets + "/cliproxyapi.nix")
  ];

  boot.kernelParams = [
    "console=ttyS0,115200"
    "console=tty0"
  ];

  systemd.network.networks.eth0 = {
    matchConfig.Name = "eth0";
    networkConfig.DHCP = "ipv4";
  };

  lantian.nginxVhosts."hostdare.zhyi.xin".sslCertificate = "lets-encrypt-zhyi.xin";

  lantian.backup.enable = false;
}
