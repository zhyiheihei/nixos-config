{
  config,
  inputs,
  lib,
  LT,
  pkgs,
  self,
  venusDirectAndroid,
  ...
}:
let
  venusKernelConfig = pkgs.runCommand "venus-kernel-config-selinux" { } ''
    sed \
      -e 's/^# CONFIG_SECURITY_NETWORK is not set/CONFIG_SECURITY_NETWORK=y/' \
      -e 's/^# CONFIG_SECURITY_SELINUX is not set/CONFIG_SECURITY_SELINUX=y/' \
      -e 's/^CONFIG_LSM=.*/CONFIG_LSM="selinux,landlock,yama,bpf"/' \
      ${inputs.venus-nixos}/nixos/kernel-config > $out
    for opt in CONFIG_SECURITY_SELINUX=y CONFIG_SECURITY_SELINUX_BOOTPARAM=y CONFIG_SECURITY_SELINUX_BOOTPARAM_VALUE=1 CONFIG_SECURITY_SELINUX_DEVELOP=y CONFIG_SECURITY_SELINUX_CHECKREQPROT_VALUE=1; do
      grep -q "^''${opt%%=*}=" $out || echo "$opt" >> $out
    done
  '';
  venusCross = self.allSystems.x86_64-linux._module.args.pkgs.pkgsCross.aarch64-multiplatform;
  venusBaseKernel = venusCross.callPackage (inputs.venus-nixos + "/nixos/kernel.nix") {
    debug = config.venus.debug.enable;
  };
  venusSelinuxKernel = venusBaseKernel.override { configfile = venusKernelConfig; };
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

  # A1 reference image for venus (Android 12 sm8450_a1 base, TEE check bypassed).
  # The stock venus kernel has CONFIG_SECURITY_SELINUX disabled, which Android 12
  # init requires for setexeccon; build the same kernel with SELinux enabled.
  security.lsm = [ "selinux" ];
  lantian.kernel = lib.mkForce venusSelinuxKernel;
  boot.kernelPackages = lib.mkOverride 40 (pkgs.linuxKernel.packagesFor venusSelinuxKernel);
  lantian.redroid.image = "localhost/mytos/a1:A1_local";
  lantian.redroid.dataDir = "/nix/persistent/var/lib/mytos/a1";
  virtualisation.oci-containers.containers.redroid = {
    image = lib.mkOverride 40 "localhost/mytos/a1:A1_local";
    entrypoint = lib.mkForce "/mftos/busybox";
    cmd = lib.mkOverride 40 [
      "sh"
      "/mftos/init.sh"
      "androidboot.dobox_tag=mytos-a1"
      "androidboot.dobox_width=720"
      "androidboot.dobox_height=1280"
      "androidboot.dobox_dpi=320"
      "androidboot.dobox_fps=60"
      "androidboot.dobox_c2=4"
      "androidboot.selinux=permissive"
      "ro.setupwizard.mode=DISABLED"
      "qemu=1"
      "androidboot.use_memfd=1"
    ];
    volumes = lib.mkOverride 40 [
      "/nix/persistent/var/lib/mytos/a1:/data:rw,rprivate"
      "/dev/dri:/dev/dri"
      "/dev/dma_heap:/dev/dma_heap"
      "/dev/video0:/dev/video0"
      "/dev/video1:/dev/video1"
      "${venusDirectAndroid}/display.jar:/system/framework/venus-direct.jar:ro"
      "${venusDirectAndroid}/libdisplay.so:/system/lib64/libvenus-direct.so:ro"
    ];
    networks = [ "bridge" ];
    tmpFs = lib.mkOverride 40 {
      "/run" = [ "mode=0755" ];
      "/dev/socket" = [ "mode=0755" ];
      "/mnt" = [ "rw" "nosuid" "nodev" "mode=0755" ];
      "/metadata" = [ "rw" "nosuid" "nodev" "mode=0755" ];
      "/linkerconfig" = [ "rw" "mode=0755" ];
      "/apex" = [ "rw" "mode=0755" ];
      "/debug_ramdisk" = [ "rw" "nosuid" "nodev" "mode=0755" ];
      "/second_stage_resources" = [ "rw" "mode=0755" ];
    };
    extraOptions = lib.mkOverride 40 [
      "--pids-limit=16384"
      "--security-opt=label=disable"
      "--security-opt=seccomp=unconfined"
      "--security-opt=unmask=all"
      "--cgroupns=private"
      "--pid=private"
      "--no-hosts"
      "--dns=none"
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
