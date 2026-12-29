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
      default = "localhost/mytos/a1:A1_local";
      description = "MYTOS A1 reference image (Android 12 sm8450_a1, TEE check bypassed).";
    };
    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/nix/persistent/var/lib/mytos/a1";
      description = "Persistent Android state directory (bind-mounted to /data).";
    };
    lanInterface = lib.mkOption {
      type = lib.types.str;
      default = "wlan0";
      description = "Host interface expected to carry the interconnect IPv4.";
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
          inherit (cfg) image;
          pull = "never";
          labels."io.containers.autoupdate" = "disabled";
          entrypoint = "/mftos/busybox";
          privileged = true;
          extraOptions = [
            "--pids-limit=16384"
            "--security-opt=label=disable"
            "--security-opt=seccomp=unconfined"
            "--security-opt=unmask=all"
            "--cgroupns=private"
            "--pid=private"
            "--no-hosts"
            "--dns=none"
          ];
          ports = [ "${LT.this.interconnect.IPv4}:5555:5555" ];
          tmpFs = {
            "/run" = [ "mode=0755" ];
            "/dev/socket" = [ "mode=0755" ];
            "/mnt" = [ "rw" "nosuid" "nodev" "mode=0755" ];
            "/metadata" = [ "rw" "nosuid" "nodev" "mode=0755" ];
            "/linkerconfig" = [ "rw" "mode=0755" ];
            "/apex" = [ "rw" "mode=0755" ];
            "/debug_ramdisk" = [ "rw" "nosuid" "nodev" "mode=0755" ];
            "/second_stage_resources" = [ "rw" "mode=0755" ];
          };
          volumes = [
            "${cfg.dataDir}:/data:rw,rprivate"
            "/dev/dri:/dev/dri"
            "/dev/video0:/dev/video0"
            "/dev/video1:/dev/video1"
            "/dev/dma_heap:/dev/dma_heap"
          ];
          cmd = [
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
          environment = LT.proxyEnvironment // {
            NO_PROXY = "${LT.proxyBypass},docker.m.daocloud.io";
          };
          preStart = ''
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
      }
    ]
  );
}
