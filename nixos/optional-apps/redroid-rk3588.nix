# MYTOS Q12 reference image (RK3588) public module.
#
# 平台要求：RK3588 + vendor kernel 的 Mali CSF/Bifrost 驱动（/dev/mali0 由宿主侧
# 硬件配置提供）。参考镜像由 mftos 仓库构建并加载到 Podman 本地镜像库，Android 状态
# 落在持久盘。
{
  config,
  lib,
  LT,
  pkgs,
  ...
}:
{
  options.lantian.redroid = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to run the reDroid Android container.";
    };
    image = lib.mkOption {
      type = lib.types.str;
      default = "localhost/mftos/rk3588:Q12_reference";
    };
    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/nix/persistent/var/lib/mftos/q12-reference";
      description = "Persistent Android state directory (bind-mounted to /data).";
    };
    # 等待该接口拿到 interconnect IPv4 后再起容器（各主机网卡命名不同，
    # opi5p 经 udev link 固定为 lan0）。
    lanInterface = lib.mkOption {
      type = lib.types.str;
      default = "lan0";
    };
  };

  config = lib.mkIf config.lantian.redroid.enable (
    lib.mkMerge [
      {
        # 聚合机器（bond0）的 interconnect IPv4 声明在 bond0.network，接口名
        # 靠 matchConfig.Name 给出；动态解析实际声明该地址的命名接口，
        # 单口/固定命名主机自动回落默认。主机显式设置优先。
        lantian.redroid.lanInterface = lib.mkDefault (
          let
            addr = "${LT.this.interconnect.IPv4}/24";
            named = lib.filterAttrs (
              _: n: (n.matchConfig.Name or null) != null && lib.elem addr (n.address or [ ])
            ) config.systemd.network.networks;
          in
          if named == { } then "lan0" else (lib.head (lib.attrNames named))
        );
      }
      {
        # Android's bpfloader requires this to remain writable/enabled. The common
        # hardening policy sets it to the irreversible value 1, which cannot be
        # changed back until reboot and makes every official reDroid image shut down.
        # Keep ADB bound to the LAN address; do not expose this host publicly.
        boot.kernel.sysctl."kernel.unprivileged_bpf_disabled" = lib.mkForce 0;

        # Android init loads the container's precompiled SELinux policy through
        # /sys/fs/selinux/load and aborts when selinuxfs is unavailable. The stock
        # NixOS lsm list omits selinux, so selinuxfs never gets registered.
        security.lsm = [ "selinux" ];

        virtualisation.oci-containers.containers.redroid = {
          image = config.lantian.redroid.image;
          pull = "never";
          labels."io.containers.autoupdate" = "disabled";
          environment.TZ = config.time.timeZone;
          privileged = true;
          extraOptions = [
            "--pids-limit=16384"
            "--security-opt=label=disable"
            "--security-opt=seccomp=unconfined"
            "--cgroupns=private"
            "--pid=private"
            "--no-hosts"
            "--dns=none"
          ];
          ports = [ "${LT.this.interconnect.IPv4}:5555:5555" ];
          tmpFs = {
            "/mnt" = [
              "rw"
              "nosuid"
              "nodev"
              "mode=0755"
            ];
            "/metadata" = [
              "rw"
              "nosuid"
              "nodev"
              "mode=0755"
            ];
            "/linkerconfig" = [
              "rw"
              "mode=0755"
            ];
            "/apex" = [
              "rw"
              "mode=0755"
            ];
            "/debug_ramdisk" = [
              "rw"
              "nosuid"
              "nodev"
              "mode=0755"
            ];
            "/second_stage_resources" = [
              "rw"
              "nosuid"
              "nodev"
              "mode=0755"
            ];
          };
          volumes = [
            "${config.lantian.redroid.dataDir}:/data:rw,rprivate"
            "/dev/dri:/dev/dri"
            "/dev/dma_heap:/dev/dma_heap"
            "/dev/mali0:/dev/mali0"
            "/dev/mpp_service:/dev/mpp_service"
            "/dev/rga:/dev/rga"
          ];
          cmd = [
            "androidboot.selinux=permissive"
            "androidboot.use_memfd=1"
            "androidboot.dobox_tag=mftos-q12"
            "androidboot.dobox_width=720"
            "androidboot.dobox_height=1280"
            "androidboot.dobox_dpi=320"
            "androidboot.dobox_fps=60"
            "androidboot.dobox_c2=4"
            "androidboot.redroid_fake_wifi=1"
            "androidboot.redroid_fake_wifi_ssid=MFTOS"
            "androidboot.redroid_fake_wifi_mac=02:4d:46:54:00:05"
            "androidboot.redroid_fake_wifi_bssid=02:4d:46:54:ff:01"
          ];
        };

        systemd.tmpfiles.settings.redroid."${config.lantian.redroid.dataDir}"."d" = {
          mode = "0771";
          user = "1000";
          group = "1000";
        };

        systemd.services.podman-redroid = {
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          environment = LT.proxyEnvironment // {
            NO_PROXY = "${LT.proxyBypass},docker.m.daocloud.io";
          };
          preStart = ''
            for attempt in $(${pkgs.coreutils}/bin/seq 1 60); do
              if ${pkgs.iproute2}/bin/ip -4 address show ${config.lantian.redroid.lanInterface} \
                | ${pkgs.gnugrep}/bin/grep -qF "inet ${LT.this.interconnect.IPv4}/24"; then
                break
              fi
              ${pkgs.coreutils}/bin/sleep 1
            done

            if ! ${pkgs.iproute2}/bin/ip -4 address show ${config.lantian.redroid.lanInterface} \
              | ${pkgs.gnugrep}/bin/grep -qF "inet ${LT.this.interconnect.IPv4}/24"; then
              echo "LAN address ${LT.this.interconnect.IPv4} is unavailable" >&2
              exit 1
            fi

            if ! test -c /dev/mali0; then
              echo "Armbian Mali CSF device /dev/mali0 is unavailable" >&2
              exit 1
            fi
          '';
        };

        systemd.services.redroid-landscape-navigation = {
          description = "Configure reDroid display, navigation, and application networking";
          wantedBy = [ "multi-user.target" ];
          after = [ "podman-redroid.service" ];
          requires = [ "podman-redroid.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            Restart = "on-failure";
            RestartSec = 5;
          };
          script = ''
            for attempt in $(${pkgs.coreutils}/bin/seq 1 90); do
              if ${pkgs.podman}/bin/podman exec redroid getprop sys.boot_completed \
                | ${pkgs.gnugrep}/bin/grep -qx 1; then
                ${pkgs.podman}/bin/podman exec redroid settings put global restricted_networking_mode 0
                ${pkgs.podman}/bin/podman exec redroid settings put global auto_time_zone 0
                ${pkgs.podman}/bin/podman exec redroid setprop persist.sys.timezone '${config.time.timeZone}'
                ${pkgs.podman}/bin/podman exec redroid sh -c 'chmod 666 /dev/mpp_service /dev/rga 2>/dev/null || true; ip rule del pref 23000 to 192.168.0.0/16 lookup 1002 2>/dev/null || true; ip rule add pref 23000 to 192.168.0.0/16 lookup 1002 2>/dev/null || true'
                exit 0
              fi
              ${pkgs.coreutils}/bin/sleep 2
            done

            echo "Q12 reference did not finish booting within 180 seconds" >&2
            exit 1
          '';
        };
      }
    ]
  );
}
