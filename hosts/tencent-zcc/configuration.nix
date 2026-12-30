{
  LT,
  ...
}:
{
  imports = [
    ../../nixos/server.nix
    ../../nixos/optional-apps/wgmesh-link-selfheal.nix
    ../../nixos/optional-apps/frp.nix

    ./hardware-configuration.nix
  ];

  systemd.network.networks.eth0 = {
    matchConfig.Name = "eth0";

    address = [ "2402:4e00:c032:7b00:c00a:73f0:2ee6:0/128" ];
    routes = [
      {
        Destination = "::/0";
        Gateway = "fe80::feee:ffff:feff:ffff";
        GatewayOnLink = true;
      }
    ];
    networkConfig = {
      DHCP = "ipv4";
      IPv6AcceptRA = "no";
    };
  };

  boot.kernelParams = [
    "console=ttyS0,115200"
    "console=tty0"
  ];

  lantian.frp.server = {
    enable = true;
    tokenFile = "common/frp-tencent-zcc.yaml";
    proxyPorts = [
      LT.port.Minecraft
      LT.port.MinecraftSecondary
      LT.port.MinecraftTertiary
    ];
  };

  lantian.firewall.chains.NAT_PREROUTING.rules = [
    {
      priority = LT.firewallPriorities.early;
      text = ''
        iifname "eth*" udp dport ${LT.portStr.DNS} return
        iifname "eth*" tcp dport ${LT.portStr.DNS} return
      '';
    }
  ];
}
