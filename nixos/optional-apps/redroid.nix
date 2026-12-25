{
  config,
  lib,
  LT,
  pkgs,
  ...
}:
let
  cfg = config.lantian.redroid;
  hardwareOverlay = cfg.hardwareDir;
  hardwareStore = pkgs.runCommand "redroid-hw" { } ''
    cp -a ${hardwareOverlay} $out
  '';
  walk =
    prefix: dir:
    lib.concatMap (
      name:
      let
        type = (builtins.readDir dir).${name};
        rel = if prefix == "" then name else "${prefix}/${name}";
      in
      if type == "directory" then walk rel (dir + "/${name}") else [ rel ]
    ) (builtins.attrNames (builtins.readDir dir));
  hardwareVolumes = map (rel: "${hardwareStore}/${rel}:/${rel}:ro") (walk "" hardwareOverlay);
in
{
  options.lantian.redroid = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to run the community reDroid Android container with host GPU and hardware video codecs.";
    };
    image = lib.mkOption {
      type = lib.types.str;
      default = "localhost/redroid:14.0.0-gapps-magisk";
      description = "Shared reDroid arm64 Android 14 image with MindTheGapps and Magisk.";
    };
    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/nix/persistent/var/lib/redroid";
      description = "Persistent Android state directory (bind-mounted to /data).";
    };
    lanInterface = lib.mkOption {
      type = lib.types.str;
      default = "wlan0";
      description = "Host interface expected to carry the interconnect IPv4.";
    };
    hardwareDir = lib.mkOption {
      type = lib.types.path;
      default = ./redroid-hw;
      description = "Board overlay directory containing Codec2 HAL, gralloc, and init overrides.";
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
          entrypoint = "/system/bin/init";
          privileged = true;
          extraOptions = [ "--pids-limit=16384" ];
          ports = [ "${LT.this.interconnect.IPv4}:5555:5555" ];
          tmpFs = {
            "/run" = [ "mode=0755" ];
            "/dev/socket" = [ "mode=0755" ];
          };
          volumes = [
            "${cfg.dataDir}:/data"
            "/dev/dri:/dev/dri"
            "/dev/video0:/dev/video0"
            "/dev/video1:/dev/video1"
            "/dev/dma_heap:/dev/dma_heap"
          ]
          ++ hardwareVolumes;
          cmd = [
            "second_stage"
            "androidboot.hardware=redroid"
            "ro.setupwizard.mode=DISABLED"
            "androidboot.use_memfd=1"
            "androidboot.redroid_gpu_mode=host"
            "androidboot.redroid_gpu_node=/dev/dri/renderD128"
            "androidboot.redroid_width=720"
            "androidboot.redroid_height=1280"
            "androidboot.redroid_fps=60"
            "androidboot.redroid_adbd_bind_eth0=1"
            "ro.adb.secure=0"
            "androidboot.redroid_fake_wifi=1"
            "ro.build.characteristics=default"
            "androidboot.fake_battery=1"
            "ro.hardware.vulkan=freedreno"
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
