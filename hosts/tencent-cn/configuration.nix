{
  lib,
  LT,
  pkgs,
  ...
}:
let
  ztControllerLocalConf = pkgs.writeText "zerotier-one-controller-local.conf" (
    builtins.toJSON {
      settings = {
        primaryPort = LT.port.ZeroTier.Controller;
        secondaryPort = LT.this.wg-lantian.forwardStart + 5;
        tertiaryPort = LT.this.wg-lantian.forwardStart + 6;
      };
    }
  );
in
{
  imports = [
    ../../nixos/server.nix
    ../../nixos/optional-apps/wgmesh-link-selfheal.nix
    ../../nixos/optional-apps/frp.nix

    ./hardware-configuration.nix

    ../../nixos/optional-apps/dex.nix
    ../../nixos/optional-apps/halo.nix
    ../../nixos/optional-apps/pocket-id.nix
    ../../nixos/optional-apps/vaultwarden.nix
    ../../nixos/optional-apps/zerotierone-controller.nix
  ];

  systemd.network.networks.eth0 = {
    matchConfig.Name = "eth0";

    address = [ "2402:4e00:c032:6100:4678:c7be:842a:0/128" ];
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
    dashboardVhost = "frpc.zhyi.xin";
    proxyPorts = [
      LT.port.Minecraft
      LT.port.MinecraftSecondary
      LT.port.MinecraftTertiary
    ];
  };

  lantian.nginxVhosts."tencent-cn.zhyi.xin".sslCertificate = "lets-encrypt-zhyi.xin";

  lantian.nginxVhosts."bitwarden.zhyi.xin".accessibleBy = lib.mkForce "public";

  lantian.firewall.chains.NAT_PREROUTING.rules = [
    {
      priority = LT.firewallPriorities.early;
      text = ''
        iifname "eth*" udp dport ${LT.portStr.DNS} return
        iifname "eth*" tcp dport ${LT.portStr.DNS} return
      '';
    }
  ];

  # ZeroTier 控制器实例默认在 secondary/tertiary 上随机绑 UDP 口，白名单
  # 模型下无法登记；这里写死到本机 wg-lantian 转发段内的固定值（节点自身
  # 的 ZT 实例占 forwardStart+3/+4，控制器用 +5/+6）。
  systemd.services.zerotierone-controller = {
    restartTriggers = [ ztControllerLocalConf ];
    preStart = lib.mkAfter ''
      ${pkgs.coreutils}/bin/install -m 0644 ${ztControllerLocalConf} /var/lib/zerotier-one-controller/local.conf
    '';
  };

  lantian.firewall.zones =
    let
      ztControllerPorts = {
        "${toString (LT.this.wg-lantian.forwardStart + 5)}".type = "local";
        "${toString (LT.this.wg-lantian.forwardStart + 6)}".type = "local";
      };
    in
    {
      WAN.udpPorts = ztControllerPorts;
      DN42.udpPorts = ztControllerPorts;
      LTNET.udpPorts = ztControllerPorts;
    };
}
