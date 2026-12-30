{
  config,
  lib,
  LT,
  pkgs,
  ...
}:
let
  cfg = config.lantian.myt-panel-sdk;

  # 官方客户端走 panel host SDK：每个设备（Android 云机）对应一台宿主上的
  # :8000 服务，客户端按设备 IP 建控制器（myt-sdk-golang api/v3 client.go）。
  # 官方不公开宿主侧实现，这里用 podman 后端补一份兼容实现。
  deviceDefaults = {
    image = "localhost/mftos/a1:A1_reference";
    width = 720;
    height = 1280;
    dpi = 320;
    model = "SM8450";
    type = "SM8450";
    version = "4.1.2";
    container = "redroid";
    indexNum = 1;
    local = false;
  };

  devices = map (d: deviceDefaults // d) cfg.devices;

  listenAddresses = if cfg.listenAddress == "0.0.0.0" then "0.0.0.0" else cfg.listenAddress;

  devicesJson = pkgs.writeText "myt-panel-sdk-devices.json" (
    builtins.toJSON (map (d: builtins.removeAttrs d [ "local" ] // { inherit (d) local; }) devices)
  );

  # 实现由 MFTOS 仓的 panel-sdk/ 维护并安装到持久目录，这里只做宿主接线
  stateRoot = "/nix/persistent/var/lib/mytos-sdk";
in
{
  options.lantian.myt-panel-sdk = {
    enable = lib.mkEnableOption "MYT panel host SDK shim";

    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "HTTP listen address of the host SDK shim.";
    };

    devices = lib.mkOption {
      default = [ ];
      description = ''
        Devices exposed by this shim. The flagged local device is backed by
        containers on this host; other entries are aggregated from remote
        hosts running the same shim.
      '';
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            id = lib.mkOption { type = lib.types.str; };
            name = lib.mkOption { type = lib.types.str; };
            ip = lib.mkOption { type = lib.types.str; };
            local = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
            container = lib.mkOption {
              type = lib.types.str;
              default = deviceDefaults.container;
            };
            image = lib.mkOption {
              type = lib.types.str;
              default = deviceDefaults.image;
            };
            width = lib.mkOption {
              type = lib.types.int;
              default = deviceDefaults.width;
            };
            height = lib.mkOption {
              type = lib.types.int;
              default = deviceDefaults.height;
            };
            dpi = lib.mkOption {
              type = lib.types.int;
              default = deviceDefaults.dpi;
            };
            model = lib.mkOption {
              type = lib.types.str;
              default = deviceDefaults.model;
            };
            type = lib.mkOption {
              type = lib.types.str;
              default = deviceDefaults.type;
            };
            version = lib.mkOption {
              type = lib.types.str;
              default = deviceDefaults.version;
              description = "Client version reported for the device.";
            };
            indexNum = lib.mkOption {
              type = lib.types.int;
              default = deviceDefaults.indexNum;
              description = "Slot number reported to the official panel; must be unique across aggregated devices.";
            };
          };
        }
      );
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.devices != [ ];
        message = "lantian.myt-panel-sdk needs at least one device.";
      }
    ];

    systemd.tmpfiles.settings.myt-panel-sdk = {
      "${stateRoot}"."d" = {
        mode = "0755";
        user = "root";
        group = "root";
      };
    };

    # 被其他宿主聚合时对外开 SDK 端口，仅限内网
    lantian.firewall.zones = lib.mkIf (cfg.listenAddress != "127.0.0.1") {
      LAN.ports."${LT.portStr.MyTAIServer.Sdk}".type = "local";
    };

    systemd.services.myt-panel-sdk = {
      description = "MYT panel host SDK API shim (podman backend)";
      wantedBy = [ "multi-user.target" ];
      after = [
        "network.target"
        "podman.socket"
      ];
      requires = [ "podman.socket" ];
      environment = {
        CONTAINER_HOST = "unix:///run/podman/podman.sock";
        HOME = "/run/myt-panel-sdk";
        MYT_LISTEN = listenAddresses;
        MYT_DEVICES = builtins.readFile devicesJson;
        MYT_STATE_ROOT = stateRoot;
        MYT_PODMAN = "${pkgs.podman}/bin/podman";
        MYT_SYSTEMCTL = "${pkgs.systemd}/bin/systemctl";
        MYT_TAR = "${pkgs.gnutar}/bin/tar";
        MYT_ZSTD = "${pkgs.zstd}/bin/zstd";
        MYT_CP = "${pkgs.coreutils}/bin/cp";
      };
      serviceConfig = {
        Type = "simple";
        RuntimeDirectory = "myt-panel-sdk";
        ExecStart = "${pkgs.python3}/bin/python3 ${stateRoot}/myt-panel-sdk-shim.py";
        Restart = "always";
        RestartSec = "5s";
        LimitNOFILE = 65535;
        ReadWritePaths = [
          stateRoot
          "/nix/persistent/var/lib/mftos"
        ];
        CapabilityBoundingSet = [
          "CAP_DAC_OVERRIDE"
          "CAP_DAC_READ_SEARCH"
          "CAP_CHOWN"
          "CAP_FOWNER"
          "CAP_KILL"
        ];
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
        # 默认 harden 拒绝 @privileged，其中包含 chown；容器数据复制需要保留属主
        SystemCallFilter = lib.mkForce [
          "@system-service"
          "~@clock"
          "~@cpu-emulation"
          "~@debug"
          "~@module"
          "~@mount"
          "~@obsolete"
          "~@raw-io"
          "~@reboot"
          "~@swap"
        ];
        # podman 启动时要读 /proc/cpuinfo，hardening 预设的 ProcSubset=pid 看不到它，
        # 会把错误写到 stderr 混进 exec 结果
        ProcSubset = "all";
        ProtectProc = "default";
      };
    };

    lantian.harden.myt-panel-sdk = {
      enable = true;
      enableConfinement = false;
    };
  };
}
