{
  lib,
  pkgs,
  config,
  LT,
  ...
}:
let
  hydraProxy = LT.proxyEnvironment // {
    HTTP_PROXY = "http://${LT.hosts.chromebox.interconnect.IPv4}:7892";
    HTTPS_PROXY = "http://${LT.hosts.chromebox.interconnect.IPv4}:7892";
    http_proxy = "http://${LT.hosts.chromebox.interconnect.IPv4}:7892";
    https_proxy = "http://${LT.hosts.chromebox.interconnect.IPv4}:7892";
  };

  umbrielOutputScript = pkgs.writeShellScript "sunshine-umbriel-output" ''
    set -eu

    name=sunshine
    base=base
    umbriel=${config.programs.umbriel.package}/bin/umbriel
    jq=${pkgs.jq}/bin/jq
    sleep=${pkgs.coreutils}/bin/sleep

    case "$1" in
      create)
        "$umbriel" output-destroy "$name" >/dev/null 2>&1 || true
        "$umbriel" output-create "$name" \
          "''${SUNSHINE_CLIENT_WIDTH:-1920}x''${SUNSHINE_CLIENT_HEIGHT:-1080}@''${SUNSHINE_CLIENT_FPS:-60}" >/dev/null
        ws="$("$umbriel" workspaces --json |
          "$jq" -r --arg out "$name" '[.[] | select(.output == $out and .active)] | first | .index // empty')"
        [ -n "$ws" ] || exit 0
        for id in $("$umbriel" windows --json |
          "$jq" -r --arg out "$name" '.[] | select(.output != $out) | .id'); do
          "$umbriel" msg window-focus "$id"
          "$umbriel" msg window-move-to-workspace-silent --index "$ws" --output "$name"
        done
        ;;
      remove)
        i=0
        while [ "$i" -lt 25 ]; do
          left="$("$umbriel" windows --json |
            "$jq" --arg out "$name" '[.[] | select(.output == $out)] | length')"
          [ "$left" = 0 ] && break
          "$sleep" 0.2
          i=$((i + 1))
        done
        target="$("$umbriel" workspaces --json |
          "$jq" -r --arg out "$name" --arg base "$base" '
            [.[] | select(.output == $base and .active)] +
            [.[] | select(.output != $out and .active)]
            | if length > 0 then "\(.[0].index) \(.[0].output)" else empty end')"
        for id in $("$umbriel" windows --json |
          "$jq" -r --arg out "$name" '.[] | select(.output == $out) | .id'); do
          [ -n "$target" ] || break
          "$umbriel" msg window-focus "$id"
          "$umbriel" msg window-move-to-workspace-silent --index "''${target%% *}" --output "''${target#* }"
        done
        "$umbriel" output-destroy "$name" >/dev/null 2>&1 || true
        ;;
    esac
  '';
in
{
  imports = [
    ../../nixos/client.nix

    ./hardware-configuration.nix

    ../../nixos/optional-apps/clash-verge.nix
    ../../nixos/optional-apps/hydra
    ../../nixos/optional-apps/krig-miner.nix
    ../../nixos/optional-apps/llama-cpp.nix
    ../../nixos/optional-apps/llama-swap
    ../../nixos/optional-apps/ncps-client.nix
    ../../nixos/optional-apps/obs-studio.nix
    ../../nixos/optional-apps/pterodactyl-wings.nix
    ../../nixos/optional-apps/syncthing/run-as-lantian.nix
    ../../nixos/optional-apps/virtualbox.nix
    ../../nixos/optional-apps/frp-client.nix
  ];

  lantian.llama-swap.models."glm-5.3-flash" = {
    mayaModel = "glm-maya-s24";
    mayaConfig = "maya-maya-s24";
  };

  # 两台测试线在本机（25566 / 25568）；远程端口跟本地一致，两个 frps 都给同一组。
  lantian.frp.client = {
    enable = true;

    servers = {
      tencent-cn.serverAddr = LT.hosts."tencent-cn".public.IPv4;
      tencent-zcc = {
        serverAddr = LT.hosts."tencent-zcc".public.IPv4;
        tokenFile = "common/frp-tencent-zcc.yaml";
      };
    };

    proxies = {
      paper-test = {
        localPort = LT.port.MinecraftSecondary;
        remotePort = LT.port.MinecraftSecondary;
      };
      paper-test-2 = {
        localPort = LT.port.MinecraftTertiary;
        remotePort = LT.port.MinecraftTertiary;
      };
    };
  };

  lantian.pterodactylWings = {
    enable = true;
    apiBind = "0.0.0.0";
    containerDns = [ "192.168.0.1" ];
    panelAddress = LT.hosts.venus.interconnect.IPv4;
    prefetchImage = "ghcr.io/zhyiheihei/zccfwq-server:latest-paper";
  };

  virtualisation.oci-containers.containers.pterodactyl-wings.environment = LT.proxyEnvironment;

  sops.secrets.ghcr-auth = {
    sopsFile = LT.secret "mcsm.yaml";
    key = "ghcr_auth";
    path = "/root/.config/containers/auth.json";
  };

  sops.secrets.pi-workbuddy-api-key = {
    sopsFile = LT.secret "llm-providers/workbuddy-api-key.yaml";
    key = "workbuddy-api-key";
    owner = "zhyi";
    group = "users";
    mode = "0400";
  };

  lantian.firewall.zones = {
    WAN = {
      ports."${LT.portStr.MinecraftSecondary}".type = "local";
      ports."${LT.portStr.MinecraftTertiary}".type = "local";
    };
    LAN = {
      ports."${LT.portStr.MinecraftSecondary}".type = "local";
      ports."${LT.portStr.MinecraftTertiary}".type = "local";
      ports."${LT.portStr.Pterodactyl.SFTP}".type = "local";
      ports."${LT.portStr.Pterodactyl.Wings}".type = "local";
    };
    LTNET = {
      ports."${LT.portStr.MinecraftSecondary}".type = "local";
      ports."${LT.portStr.MinecraftTertiary}".type = "local";
      ports."${LT.portStr.Pterodactyl.SFTP}".type = "local";
      ports."${LT.portStr.Pterodactyl.Wings}".type = "local";
    };
  };

  lantian.backup.enable = true;

  lantian.hidpi = 1.6;

  # Turing 卡空闲时掉总线（Xid 79）：关掉驱动的运行时电源管理
  boot.extraModprobeConfig = ''
    options nvidia NVreg_DynamicPowerManagement=0x00
  '';

  nix.settings.extra-system-features = [ "aarch64-cross" ];

  lantian.qemu-user-static-binfmt.enable = true;

  sops.secrets.hydra-queue-runner-token = {
    sopsFile = LT.secret "hydra.yaml";
    mode = "0440";
    owner = "hydra-builder";
    group = "hydra";
  };

  systemd.services.hydra-evaluator.environment = hydraProxy;
  systemd.services.hydra-queue-runner.environment = hydraProxy;
  systemd.services.hydra-builder.environment = hydraProxy;

  services.hydra-builder = {
    enable = true;
    authorizationFile = config.sops.secrets.hydra-queue-runner-token.path;
  };

  systemd.timers.hydra-check-kernel-jobsets.enable = false;

  services.hydra.evaluatorSettings = {
    allow_import_from_derivation = true;
    evaluator_workers = 1;
    evaluator_max_memory_size = 8192;
    eval_timeout = 7200;
  };
  services.hydra.queueRunner.package =
    (pkgs.hydra-queue-runner.override {
      withOtel = config.services.hydra.queueRunner.otel.enable;
    }).overrideAttrs
      (old: {
        patches = (old.patches or [ ]) ++ [ ../../patches/hydra-queue-runner-resolve-inputs.patch ];
      });

  services.hydra-builder.settings = {
    maxJobs = 2;
    memPsiThreshold = 65.0;
    ioPsiThreshold = 60.0;
    supportedFeatures = [
      "aarch64-cross"
      "benchmark"
      "gccarch-x86-64"
      "kvm"
      "nixos-test"
    ];
  };

  environment.etc."hydra/builder-big.toml".source =
    (pkgs.formats.toml { }).generate "builder-big.toml"
      (
        lib.filterAttrsRecursive (_: v: v != null) (
          lib.recursiveUpdate config.services.hydra-builder.settings {
            maxJobs = 1;
            buildCores = 8;
            mandatoryFeatures = [ "big-parallel" ];
            supportedFeatures = [
              "aarch64-cross"
              "benchmark"
              "big-parallel"
              "gccarch-x86-64"
              "kvm"
              "nixos-test"
            ];
            speedFactor = 5;
          }
        )
      );

  systemd.services.hydra-builder-big = {
    description = "Hydra build agent (big-parallel lane)";
    requires = [ "nix-daemon.socket" ];
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];

    environment = hydraProxy // {
      NIX_REMOTE = "daemon";
      RUST_BACKTRACE = "1";
      HOME = "/run/hydra-builder-big";
      HYDRA_PROGRAM_NIX = lib.getExe' config.nix.package "nix";
    };

    path = [ config.nix.package ];

    serviceConfig = {
      Type = "notify";
      Restart = "always";
      RestartSec = "5s";
      LimitNOFILE = 1024 * 1024;
      ManagedOOMPreference = "avoid";
      ExecStart = lib.escapeShellArgs [
        (lib.getExe config.services.hydra-builder.package)
        "--gateway-endpoint"
        config.services.hydra-builder.queueRunnerAddr
        "--config-path"
        "/etc/hydra/builder-big.toml"
        "--authorization-file"
        config.sops.secrets.hydra-queue-runner-token.path
      ];

      User = "hydra-builder";
      Group = "hydra";

      RuntimeDirectory = "hydra-builder-big";

      ReadWritePaths = [
        "/nix/var/nix/gcroots/"
        "/nix/var/nix/daemon-socket/socket"
      ];
      ReadOnlyPaths = [ "/nix/" ];

      CapabilityBoundingSet = "";
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateMounts = true;
      PrivateTmp = true;
      PrivateUsers = true;
      ProtectClock = true;
      ProtectControlGroups = true;
      ProtectHome = true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      ProtectSystem = "strict";
      RemoveIPC = true;
      RestrictNamespaces = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
      SystemCallArchitectures = "native";
      SystemCallFilter = [
        "@system-service"
        "~@privileged"
        "~@resources"
      ];
      UMask = "0077";
    };
  };

  networking.networkmanager.ensureProfiles.profiles.ml-builder-lan = {
    connection = {
      id = "ml-builder-lan";
      uuid = "a3c0f5f2-7e1b-4d4a-9b0e-2f6c8d51e7a4";
      type = "ethernet";
      interface-name = "eth0";
      autoconnect = true;
      autoconnect-priority = 100;
    };
    ipv4 = {
      method = "manual";
      address1 = "${LT.this.interconnect.IPv4}/24,192.168.0.1";
      dns = config.lantian.netns.coredns-client.ipv4;
    };
    ipv6.method = "auto";
  };

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = false;
  };

  virtualisation.waydroid.enable = true;

  systemd.tmpfiles.rules = [
    "L+ /etc/waydroid-extra/images - - - - /nix/persistent/waydroid/images"
  ];

  lantian.zcode.enable = true;

  nix.settings.build-dir = lib.mkForce "/nix/build-dir";
  systemd.services.nix-daemon.environment = hydraProxy;
  systemd.services.nix-daemon.unitConfig.RequiresMountsFor = [ "/nix/build-dir" ];
  systemd.tmpfiles.settings.ml-builder-build-dir."/nix/build-dir"."d" = {
    mode = "0755";
    user = "root";
    group = "root";
  };

  nix.settings = {

    builders-use-substitutes = lib.mkForce false;

    max-jobs = 2;
    cores = 8;
  };

  services.openssh.settings.MaxStartups = "64:30:128";

  services.sunshine = {
    enable = true;
    package = pkgs.sunshine.override {
      cudaSupport = true;
    };
    settings = {
      capture = "wlr";
      encoder = "nvenc";
      output_name = "sunshine";
      global_prep_cmd = builtins.toJSON [
        {
          do = "${umbrielOutputScript} create";
          undo = "${umbrielOutputScript} remove";
        }
      ];
      csrf_allowed_origins = "https://192.168.0.50:47990,https://198.18.0.114:47990,https://ml-builder.zhyi.xin:47990";
    };
  };

  environment.systemPackages = with pkgs; [
    attic-client
    gnumake
    tmux
    btop
  ];

  systemd.services."container@".serviceConfig.RestartSec = "5s";

  lantian.krig-miner = {
    enable = false;
    pool = "stratum+ssl://prl-hk.kryptex.network:8048";
    wallet = "krxYNEN98Q";
    extraArgs = [
      "--devices-pci"
      "01:00.0"
    ];
    instances.quantus = {
      enable = true;
      coin = "quantus";
      pool = "stratum+ssl://qtc-hk.kryptex.network:8049";
      wallet = "krxYNEN98Q";
      worker = "worker";
      extraArgs = [
        "--devices-pci"
        "05:00.0"
      ];
    };
  };

  services.scx-loader.enable = lib.mkForce false;
}
