{
  config,
  lib,
  LT,
  pkgs,
  ...
}:
{
  options.lantian.redroidQualcomm = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to run the community reDroid Android container (Adreno/freedreno host GPU).";
    };
    image = lib.mkOption {
      type = lib.types.str;
      default = "docker.io/nvt1904/redroid-a14-gapps-nosecure-arm64:4bf9237";
      description = "Community arm64 reDroid Android 14 image with GApps.";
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
  };

  config = lib.mkIf config.lantian.redroidQualcomm.enable (
    lib.mkMerge [
      {
        lantian.redroidQualcomm.lanInterface = lib.mkDefault (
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
        # Android bpfloader requires this; the fleet hardening default (1) kills reDroid images.
        boot.kernel.sysctl."kernel.unprivileged_bpf_disabled" = lib.mkForce 0;

        virtualisation.oci-containers.containers.redroid = {
          image = config.lantian.redroidQualcomm.image;
          labels."io.containers.autoupdate" = "registry";
          privileged = true;
          # Android needs well over podman's default 2048 PIDs; 16384 matches the RK3588 module.
          extraOptions = [ "--pids-limit=16384" ];
          ports = [ "${LT.this.interconnect.IPv4}:5555:5555" ];
          volumes = [
            "${config.lantian.redroidQualcomm.dataDir}:/data"
            "/dev/dri:/dev/dri"
          ];
          cmd = [
            "androidboot.use_memfd=1"
            "androidboot.redroid_gpu_mode=host"
            "androidboot.redroid_gpu_node=/dev/dri/renderD128"
            "androidboot.redroid_width=720"
            "androidboot.redroid_height=1280"
            "androidboot.redroid_fps=60"
            # ADB is exposed only on the home-LAN address; never publish this host publicly.
            "androidboot.redroid_adbd_bind_eth0=1"
            "ro.adb.secure=0"
            "androidboot.redroid_fake_wifi=1"
            "ro.build.characteristics=default"
          ];
        };

        systemd.tmpfiles.settings.redroid."${config.lantian.redroidQualcomm.dataDir}"."d" = {
          mode = "0700";
          user = "root";
          group = "root";
        };

        systemd.services.podman-redroid = {
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          environment = LT.proxyEnvironment // {
            NO_PROXY = "${LT.proxyBypass},docker.m.daocloud.io";
          };
          preStart = ''
            for attempt in $(${pkgs.coreutils}/bin/seq 1 60); do
              if ${pkgs.iproute2}/bin/ip -4 address show ${config.lantian.redroidQualcomm.lanInterface} \
                | ${pkgs.gnugrep}/bin/grep -qF "inet ${LT.this.interconnect.IPv4}/24"; then
                break
              fi
              ${pkgs.coreutils}/bin/sleep 1
            done

            if ! ${pkgs.iproute2}/bin/ip -4 address show ${config.lantian.redroidQualcomm.lanInterface} \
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
      }
    ]
  );
}
