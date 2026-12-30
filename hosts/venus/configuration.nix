{
  inputs,
  lib,
  LT,
  pkgs,
  self,
  venusDirectAndroid,
  ...
}:
let
  venusCross = self.allSystems.x86_64-linux._module.args.pkgs.pkgsCross.aarch64-multiplatform;
  venusDirectAndroidA1 = import ./venus-direct-a1/android.nix {
    pkgs = import inputs.nixpkgs.outPath {
      system = "x86_64-linux";
      config = {
        allowUnfree = true;
        android_sdk.accept_license = true;
      };
    };
  };
  venusKernelConfig =
    let
      base = builtins.readFile (inputs.venus-nixos + "/nixos/kernel-config");
      lines = builtins.filter (
        l:
        !(lib.hasPrefix "CONFIG_INITRAMFS_SOURCE=" l)
        && !(lib.hasPrefix "CONFIG_SECURITY_SELINUX" l)
        && !(lib.hasPrefix "CONFIG_SECURITY_SELINUX_BOOTPARAM" l)
        && !(lib.hasPrefix "CONFIG_SECURITY_SELINUX_DEVELOP" l)
        && !(lib.hasPrefix "CONFIG_SECURITY_SELINUX_CHECKREQPROT" l)
        && !(lib.hasPrefix "CONFIG_NET_KEY" l)
        && !(lib.hasPrefix "CONFIG_XFRM_USER" l)
      ) (lib.splitString "\n" base);
      lines' = map (
        l:
        if lib.hasPrefix "CONFIG_LSM=" l then
          ''CONFIG_LSM="selinux,landlock,yama,bpf"''
        else if l == "# CONFIG_SECURITY_NETWORK is not set" then
          "CONFIG_SECURITY_NETWORK=y"
        else
          l
      ) lines;
    in
    builtins.toFile "venus-kernel-config-selinux" (
      lib.concatStringsSep "\n" (
        lines'
        ++ [
          "CONFIG_SECURITY_SELINUX=y"
          "CONFIG_SECURITY_SELINUX_BOOTPARAM=y"
          "CONFIG_SECURITY_SELINUX_BOOTPARAM_VALUE=1"
          "CONFIG_SECURITY_SELINUX_DEVELOP=y"
          "CONFIG_SECURITY_SELINUX_CHECKREQPROT_VALUE=1"
          "CONFIG_NET_KEY=y"
          "CONFIG_XFRM_USER=y"
        ]
      )
      + "\n"
    );
  venusLinux = import (inputs.venus-nixos + "/nixos/linux-source.nix") {
    pkgs = venusCross;
    inherit lib;
  };
  venusKernelParsedConfig = import (inputs.venus-nixos + "/nixos/kernel-config-parse.nix") {
    inherit lib;
  } venusKernelConfig;
  venusSelinuxKernel = venusCross.linuxKernel.manualConfig {
    pname = "linux-venus";
    inherit (venusLinux) version;
    modDirVersion = venusLinux.version;
    src = venusLinux.patchedSrc;
    configfile = venusKernelConfig;
    config = venusKernelParsedConfig;
  };
in
{
  imports = [
    ../../nixos/server.nix
    ../../nixos/optional-apps/wgmesh-link-selfheal.nix

    ./hardware-configuration.nix

    inputs.venus-nixos.nixosModules.venus

    ../../nixos/optional-apps/ncps-client.nix
    # ../../nixos/optional-apps/pterodactyl.nix
    ../../nixos/optional-apps/frp-client.nix
    ../../nixos/optional-apps/redroid.nix
    ../../nixos/optional-apps/myt-panel-sdk.nix
  ];

  # Android 12 variant of the venus direct display bridge.
  _module.args.venusDirectAndroid = lib.mkForce venusDirectAndroidA1;

  # A1 reference image for venus (Android 12 sm8450_a1 base, TEE check bypassed).
  # The stock venus kernel has CONFIG_SECURITY_SELINUX disabled, which Android 12
  # init requires for setexeccon; build the same kernel with SELinux enabled.
  security.lsm = [ "selinux" ];
  # Overlayfs is a module in this kernel; without loading it podman falls back to
  # fuse-overlayfs, which does not support security.selinux xattrs. Android 12
  # init's restorecon then fails and early-init exec services abort with
  # "incorrect label", rebooting before any Android services start.
  boot.kernelModules = [ "overlay" ];
  lantian.kernel = lib.mkOverride 10 venusSelinuxKernel;
  boot.kernelPackages = lib.mkOverride 10 (venusCross.linuxKernel.packagesFor venusSelinuxKernel);
  lantian.redroid.extraVolumes = [
    "${venusDirectAndroid}/display.jar:/system/framework/venus-direct.jar:ro"
    "${venusDirectAndroid}/libdisplay.so:/system/lib64/libvenus-direct.so:ro"
  ];

  # 本机 A1 云机的 panel host SDK，由 opi5p 的单点 MCP 聚合
  lantian.redroid.startRtc = true;

  lantian.myt-panel-sdk = {
    enable = true;
    listenAddress = "0.0.0.0";
    devices = [
      {
        id = "mftos-a1-venus";
        name = "a1-venus";
        ip = "127.0.0.1";
        local = true;
      }
    ];
  };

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

  #   lantian.pterodactyl.enable = true;

  #   lantian.pterodactyl.containerHosts."ml-builder.ltnet.zhyi.xin" =
  #     LT.hosts.ml-builder.interconnect.IPv4;

  #   lantian.pterodactyl.containerHosts."node2.zhyi.xin" = "10.88.0.1";

  #   lantian.pterodactylWings.prefetchImage = serverImage;

  #   lantian.nginxVhosts."panel.zhyi.xin".extraConfig = ''
  #     allow 10.88.0.0/16;
  #     allow ${LT.hosts.ml-builder.interconnect.IPv4};
  #     allow 127.0.0.1;
  #     allow ::1;
  #     deny all;
  #     error_page 403 /444.internal;
  #   '';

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
  # virtualisation.oci-containers.containers.pterodactyl-wings.environment = LT.proxyEnvironment;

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
