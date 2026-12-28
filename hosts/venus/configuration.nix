{
  inputs,
  lib,
  LT,
  pkgs,
  ...
}:
let
  serverImage = "ghcr.io/zhyiheihei/zccfwq-server:latest-paper";
in
{
  imports = [
    ../../nixos/server.nix

    ./hardware-configuration.nix

    inputs.venus-nixos.nixosModules.venus

    ../../nixos/optional-apps/ncps-client.nix
    ../../nixos/optional-apps/pterodactyl.nix
    ../../nixos/optional-apps/frp-client.nix
    ../../nixos/optional-apps/redroid.nix
  ];

  lantian.redroid.hardwareDir = inputs.venus-nixos + "/nixos/venus-redroid-hw";

  # 正式线实例在本机 25565；两个 frps 同时注册同一 remotePort，玩家从哪边进都是这台。
  lantian.frp.client = {
    enable = true;

    servers = {
      tencent-cn.serverAddr = LT.hosts."tencent-cn".public.IPv4;
      tencent-zcc = {
        serverAddr = LT.hosts."tencent-zcc".public.IPv4;
        tokenFile = "common/frp-tencent-zcc.yaml";
      };
    };

    proxies.minecraft = {
      localPort = LT.port.Minecraft;
      remotePort = LT.port.Minecraft;
    };
  };

  lantian.backup = {
    enable = true;
    resticRepos = [ "home" ];
  };

  lantian.pterodactyl.enable = true;

  lantian.pterodactyl.containerHosts."ml-builder.ltnet.zhyi.xin" =
    LT.hosts.ml-builder.interconnect.IPv4;

  lantian.pterodactyl.containerHosts."node2.zhyi.xin" = "10.88.0.1";

  lantian.pterodactylWings.prefetchImage = serverImage;

  lantian.nginxVhosts."panel.zhyi.xin".extraConfig = ''
    allow 10.88.0.0/16;
    allow ${LT.hosts.ml-builder.interconnect.IPv4};
    allow 127.0.0.1;
    allow ::1;
    deny all;
    error_page 403 /444.internal;
  '';

  lantian.nginxVhosts."node2.zhyi.xin" = {
    locations."/" = {
      proxyPass = "http://${LT.hosts.ml-builder.interconnect.IPv4}:${LT.portStr.Pterodactyl.Wings}";
      proxyWebsockets = true;
      proxyNoTimeout = true;
    };

    sslCertificate = "lets-encrypt-zhyi.xin";
    accessibleBy = "public";
    noIndex.enable = true;
  };

  lantian.nginxVhosts."map.mc.zhyi.xin" = {
    locations."/" = {
      proxyPass = "http://127.0.0.1:${LT.portStr.MinecraftMap}";
      proxyWebsockets = true;
      proxyNoTimeout = true;
    };

    sslCertificate = "lets-encrypt-mc.zhyi.xin";
    noIndex.enable = true;
  };

  networking.nameservers = lib.mkForce [ "192.168.0.1" ];

  networking.modemmanager.package = pkgs.modemmanager.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../../patches/modemmanager-netlink-uaf.patch ];
  });

  lantian.firewall.zones = {
    WAN.ports."${LT.portStr.Minecraft}".type = "local";
    WAN.ports."${LT.portStr.Pterodactyl.SFTP}".type = "local";
    LAN = {
      ports."${LT.portStr.Minecraft}".type = "local";
      ports."${LT.portStr.Pterodactyl.SFTP}".type = "local";
      ports."5555".type = "local";
      udpPorts."9993".type = "local";
    };
    LTNET = {
      ports."${LT.portStr.Minecraft}".type = "local";
      ports."${LT.portStr.Pterodactyl.SFTP}".type = "local";
      ports."5555".type = "local";
    };
  };

  lantian.port-audit.knownViolations = [ LT.port.MinecraftMap ];

  systemd.tmpfiles.rules = [ "d /var/log/audit 0750 root root -" ];

  systemd.services.podman.environment = LT.proxyEnvironment;
  virtualisation.oci-containers.containers.pterodactyl-wings.environment = LT.proxyEnvironment;

  # 私有镜像凭据：pterodactyl/wings 用 podman 拉 ghcr.io/<owner>/zccfwq-server:<tag>，
  # 凭据得是 podman 认的 auth.json（整份 JSON 字符串），直接落到 podman 的默认路径。
  # 2026-11-27 迁 MCSM → pterodactyl 时这段被一并删掉，于是
  # /root/.config/containers/auth.json 成了悬空软链、podman 拉镜像 denied；现在补回来。
  # 值在 mcsm.yaml 的 ghcr_auth（已轮换为只读包 token）；文件名是历史债，暂不改名。
  sops.secrets.ghcr-auth = {
    sopsFile = LT.secret "mcsm.yaml";
    key = "ghcr_auth";
    path = "/root/.config/containers/auth.json";
  };
}
