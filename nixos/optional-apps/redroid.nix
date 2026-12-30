{
  config,
  lib,
  LT,
  pkgs,
  ...
}:
let
  cfg = config.lantian.redroid;
in
{
  options.lantian.redroid = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to run the MYTOS A1 reference container.";
    };
    image = lib.mkOption {
      type = lib.types.str;
      default = "localhost/mftos/a1:A1_reference";
      description = "MYTOS A1 reference image (Android 12 sm8450_a1, TEE check bypassed).";
    };
    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/nix/persistent/var/lib/mftos/a1-reference";
      description = "Persistent Android state directory (bind-mounted to /data).";
    };
    imageTar = lib.mkOption {
      type = lib.types.str;
      default = "/nix/persistent/var/lib/mftos/a1-reference.tar";
      description = "Fallback archive loaded when the local image was pruned.";
    };
    extraVolumes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional bind mounts for host-specific integration.";
    };
    lanInterface = lib.mkOption {
      type = lib.types.str;
      default = "wlan0";
      description = "Host interface expected to carry the interconnect IPv4.";
    };
    startRtc = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Run the MYT WebRTC endpoint from /data/local/tmp/rtc inside the container.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        lantian.redroid.lanInterface = lib.mkDefault (
          let
            addr = "${LT.this.interconnect.IPv4}/24";
            named = lib.filterAttrs (
              _: n: (n.matchConfig.Name or null) != null && lib.elem addr (n.address or [ ])
            ) config.systemd.network.networks;
          in
          if named == { } then "wlan0" else (lib.head (lib.mapAttrsToList (_: n: n.matchConfig.Name) named))
        );
      }
      {
        boot.kernel.sysctl."kernel.unprivileged_bpf_disabled" = lib.mkForce 0;

        virtualisation.oci-containers.containers.redroid = {
          image = lib.mkOverride 10 cfg.image;
          pull = lib.mkOverride 10 "never";
          labels."io.containers.autoupdate" = lib.mkOverride 10 "disabled";
          entrypoint = lib.mkOverride 10 "/mftos/busybox";
          privileged = lib.mkOverride 10 true;
          extraOptions = lib.mkOverride 10 [
            "--pids-limit=16384"
            "--security-opt=label=disable"
            "--security-opt=seccomp=unconfined"
            "--security-opt=unmask=all"
            "--cgroupns=private"
            "--pid=private"
            "--no-hosts"
            "--dns=none"
          ];
          ports = lib.mkOverride 10 [ "${LT.this.interconnect.IPv4}:5555:5555" ];
          networks = lib.mkOverride 10 [ "bridge" ];
          tmpFs = lib.mkOverride 10 {
            "/run" = [ "mode=0755" ];
            "/dev/socket" = [ "mode=0755" ];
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
              "mode=0755"
            ];
          };
          volumes = lib.mkOverride 10 (
            [
              "${cfg.dataDir}:/data:rw,rprivate"
              "/dev/dri:/dev/dri"
              "/dev/dma_heap:/dev/dma_heap"
              "/dev/video0:/dev/video0"
              "/dev/video1:/dev/video1"
            ]
            ++ cfg.extraVolumes
          );
          cmd = lib.mkOverride 10 [
            "sh"
            "/mftos/init.sh"
            "androidboot.dobox_tag=mftos-a1"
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
        };

        systemd.tmpfiles.settings.redroid."${cfg.dataDir}"."d" = {
          mode = ":0700";
          user = ":root";
          group = ":root";
        };

        networking.nftables.tables.redroid_dns = {
          family = "ip";
          content = ''
            chain prerouting {
              type nat hook prerouting priority dstnat; policy accept;
              ip saddr 10.88.0.0/16 ip daddr 8.8.8.8 udp dport 53 dnat to 192.168.0.1:53
              ip saddr 10.88.0.0/16 ip daddr 8.8.8.8 tcp dport 53 dnat to 192.168.0.1:53
            }
          '';
        };

        systemd.services.podman-redroid = {
          wants = [ "network-online.target" ];
          after = [
            "network-online.target"
            "systemd-modules-load.service"
          ];
          requires = [ "systemd-modules-load.service" ];
          unitConfig.ConditionPathExists = "!/nix/persistent/var/lib/mytos-sdk/deleted-redroid";
          environment = LT.proxyEnvironment // {
            NO_PROXY = "${LT.proxyBypass},docker.m.daocloud.io";
          };
          preStart = ''
            ${pkgs.kmod}/bin/modprobe overlay || true
            if ! ${pkgs.podman}/bin/podman image exists ${lib.escapeShellArg cfg.image}; then
              if test -f ${lib.escapeShellArg cfg.imageTar}; then
                ${pkgs.podman}/bin/podman load -i ${lib.escapeShellArg cfg.imageTar} >/dev/null
              else
                echo "image ${cfg.image} is missing and ${cfg.imageTar} is absent" >&2
                exit 1
              fi
            fi

            for attempt in $(${pkgs.coreutils}/bin/seq 1 60); do
              if ${pkgs.iproute2}/bin/ip -4 address show ${cfg.lanInterface} \
                | ${pkgs.gnugrep}/bin/grep -qF "inet ${LT.this.interconnect.IPv4}/24"; then
                break
              fi
              ${pkgs.coreutils}/bin/sleep 1
            done

            if ! ${pkgs.iproute2}/bin/ip -4 address show ${cfg.lanInterface} \
              | ${pkgs.gnugrep}/bin/grep -qF "inet ${LT.this.interconnect.IPv4}/24"; then
              echo "LAN address ${LT.this.interconnect.IPv4} is unavailable" >&2
              exit 1
            fi

            if ! test -c /dev/dri/renderD128; then
              echo "DRM msm render node /dev/dri/renderD128 is unavailable" >&2
              exit 1
            fi
          '';
        };

        systemd.services.redroid-poststart = {
          after = [ "podman-redroid.service" ];
          wants = [ "podman-redroid.service" ];
          wantedBy = [ "multi-user.target" ];
          partOf = [ "podman-redroid.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            for attempt in $(${pkgs.coreutils}/bin/seq 1 120); do
              ${pkgs.podman}/bin/podman exec redroid sh -c 'mount -o remount,rw / 2>/dev/null || true; ln -sf /sbin/su /system/bin/su 2>/dev/null || true' >/dev/null 2>&1 || true
              if [ "$(${pkgs.podman}/bin/podman exec redroid getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then
                ${pkgs.podman}/bin/podman exec redroid settings put global auto_time_zone 0 || true
                ${pkgs.podman}/bin/podman exec redroid settings put global captive_portal_mode 0 || true
                ${pkgs.podman}/bin/podman exec redroid settings put global private_dns_mode off || true
                ${pkgs.podman}/bin/podman exec redroid setprop persist.sys.timezone '${config.time.timeZone}' || true
                exit 0
              fi
              ${pkgs.coreutils}/bin/sleep 2
            done
            echo "reDroid did not finish booting within 240 seconds" >&2
            exit 1
          '';
        };

        systemd.services.myt-a1-rtc = lib.mkIf cfg.startRtc {
          description = "MYT A1 WebRTC endpoint (rtc) inside redroid";
          wantedBy = [ "multi-user.target" ];
          wants = [ "redroid-poststart.service" ];
          after = [
            "podman-redroid.service"
            "redroid-poststart.service"
            "podman.socket"
          ];
          requires = [ "podman.socket" ];
          environment = {
            CONTAINER_HOST = "unix:///run/podman/podman.sock";
            HOME = "/run/myt-a1-rtc";
            PODMAN = "${pkgs.podman}/bin/podman";
          };
          serviceConfig = {
            Type = "simple";
            ExecStart = "${pkgs.bash}/bin/bash /nix/persistent/var/lib/mytos-sdk/start-a1-rtc.sh";
            Restart = "always";
            RestartSec = "3s";
            RuntimeDirectory = "myt-a1-rtc";
            ProcSubset = "all";
            ProtectProc = "default";
          };
        };

        lantian.harden.myt-a1-rtc = lib.mkIf cfg.startRtc {
          enable = true;
          enableConfinement = false;
        };
      }
    ]
  );
}
