{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.lantian.clash-verge.ltnetCompat;
  vergePackage = pkgs.callPackage ../../pkgs/clash-verge-rev { };

  vergeDataDir = "${
    config.users.users.${cfg.user}.home
  }/.local/share/io.github.clash-verge-rev.clash-verge-rev";
  vergeProfilesDir = "${vergeDataDir}/profiles";

  # LTNET / dn42 豁免规则。只保留订阅（ACL4SSR 全量模板）里没有的条目：
  # RFC1918/loopback/CGNAT/链路本地等私网直连订阅已自带，不再重复前置。
  ltnetRules = [
    "DOMAIN,cache.zhyi.xin,🔰 节点选择"
    "DOMAIN-SUFFIX,zhyi.xin,DIRECT"
    "DOMAIN-SUFFIX,zhyi.dn42,DIRECT"
    "PROCESS-NAME,zerotier-one,DIRECT"
    "DST-PORT,9993,DIRECT"
    "IP-CIDR,198.18.0.0/15,DIRECT,no-resolve"
    "IP-CIDR6,fdd8:1938:4e88::/48,DIRECT,no-resolve"
  ];

  scriptRules = lib.concatStringsSep "\n" (map (r: "    \"${r}\",") ltnetRules);

  # Verge 全局 Merge：两个实质修改——DNS 段 + TUN 路由豁免。在 Verge 增强
  # 链中对每个订阅深合并生效（实测 2.5.2 下 dns 字段存活）。
  # TUN 设备地址由 mihomo 从 fake-ip-range 自动派生，见下。
  mergeYaml = pkgs.writeText "clash-verge-merge-ltnet.yaml" ''
    # LTNET / dn42 兼容层 —— 本文件由 NixOS 管理（勿在 Verge GUI 中编辑），
    # 修改请改 nixos/optional-apps/clash-verge.nix。部署后重启 Verge 或重新
    # 激活订阅生效。
    dns:
      enable: true
      ipv6: false
      enhanced-mode: fake-ip
      # 默认池 198.18.0.1/16 与 LTNET 198.18.0.0/15 完全重叠：TUN 开启后所有
      # 域名解析被劫持应答为 fake-ip，该地址又撞上主表里 ZeroTier 的 /15 路由
      # 被丢进隧道黑洞，导致整机断网。迁出至 28.0.0.0/8（未被本机任何路由
      # 前缀覆盖；与 FlClash 覆写 28.0.0.1/16 同思路）。TUN 设备地址随池子
      # 派生为 28.0.0.1/30，同步离开 LTNET。
      fake-ip-range: 28.0.0.1/8
      fake-ip-filter:
        - "*.lan"
        - "+.local"
        # 内网域名必须拿真实 LTNET IP：mihomo 出站绑定物理网卡
        # （auto-detect-interface），够不到 LTNET，绝不能让它经手内网连接；
        # 真实 IP 交给内核后由主表路由直走 ZeroTier。
        - "+.zhyi.xin"
        # zhyi.cc 主域已在 gcore 托管且仍存活（apex A + lg.zhyi.cc + 邮件），
        # 且 asn.zhyi.cc 是 LTNET 公网 ASN zone（ltnet-scripts/zones）；
        # fake-ip 会把这些域交给 mihomo 代理出口，故保真实 IP 直连。
        - "+.zhyi.cc"
        - localhost.ptlogin2.qq.com
      default-nameserver:
        - 223.5.5.5
        - 223.6.6.6
      nameserver:
        - https://120.53.53.53/dns-query
        - https://223.5.5.5/dns-query
      proxy-server-nameserver:
        - https://120.53.53.53/dns-query
        - https://223.5.5.5/dns-query
    # LTNET 公网载体端点从 TUN 自动路由中豁免：ZeroTier 自己的 UDP 载体
    # （peer 公网地址 + PLANET 根）一旦穿 TUN，core 重启/重建即整机断连，
    # 且多路径在直连与 TUN 中继之间横跳。内核层直接走主表物理口，
    # PROCESS-NAME/DST-PORT 规则只免代理节点、免不了 TUN 本身。
    # fleet 新增公网主机时同步补条目；家内网段走主表更具体路由，无需列出。
    tun:
      route-exclude-address:
        - 43.155.239.124/32            # tencent
        - 240d:c000:f05f:8900::/64     # tencent v6
        - 123.206.117.194/32           # tencent-cn
        - 2402:4e00:c032:6100::/64     # tencent-cn v6
        - 101.96.199.157/32            # volcengine
        - 203.55.176.158/32            # greencloud
        - 2a11:8083:11:191b::/64       # greencloud v6
        - 45.159.48.76/32              # greencloud-jp
        - 2403:71c0:2000:1253::/64     # greencloud-jp v6
        - 36.50.85.113/32              # hostdare
        - 84.17.53.155/32              # ZeroTier PLANET root
        - 185.152.67.145/32            # ZeroTier PLANET root
        - 2605:9880:400:c3::/64        # ZeroTier PLANET root
        - 2a02:6ea0:d368::/48          # ZeroTier PLANET root
  '';

  # Verge 全局 Script：规则前置必须走这里——实测 Merge 的 prepend-rules 键
  # 只被 Verge 原样透传进最终配置，mihomo 忽略未知键，规则并不生效。
  scriptJs = pkgs.writeText "clash-verge-script-ltnet.js" ''
    // LTNET / dn42 豁免规则前置 —— 本文件由 NixOS 管理（勿在 Verge GUI 中编辑）。
    function main(config) {
      var ltnetRules = [
    ${scriptRules}
      ];
      config.rules = ltnetRules.concat(config.rules || []);
      return config;
    }
  '';

  owner = {
    inherit (cfg) user;
    group = config.users.users.${cfg.user}.group;
  };
in
{
  # Clash Verge Rev：FlClash 式的图形代理客户端（托盘 + 一键开关 + 订阅）。
  #
  # - serviceMode：跑 clash-verge-service（root systemd 服务，GUI 经 IPC 控制），
  #   TUN 模式依赖它。
  # - tunMode：给 GUI 二进制加 cap_net_admin/raw 的 wrapper，并放开 rp_filter；
  #   无服务时 TUN 也可用 wrapper 自行提权。
  # - 分流规则由订阅下发。greencloud sublinkpro 的 /c/ 统一订阅实际下发
  #   ACL4SSR 全量模板（不含 LTNET/ZeroTier 豁免），仓库内的
  #   sublinkpro/clash.yaml 是本网络设计的权威订阅模板；两者都不感知
  #   mihomo 与网络层的地址冲突，因此客户端侧由下方 ltnetCompat 注入
  #   verge 全局 Merge + Script 兼容层。
  # - 订阅地址见 greencloud:/var/lib/sublinkpro/unified-subscription.txt
  #   （统一订阅 Clash/Mihomo 链接），在 GUI「订阅」页导入即可。

  # 订阅模板的 fake-ip 网段已直连，这里兜底防止 mihomo DNS 劫持期间的 rp_filter 丢包。
  config = lib.mkMerge [
    (lib.mkIf config.lantian.clash-verge.enable {
      environment.systemPackages = [
        config.lantian.clash-verge.package
        (lib.mkIf config.lantian.clash-verge.autoStart (
          pkgs.makeAutostartItem {
            name = "clash-verge";
            package = config.lantian.clash-verge.package;
          }
        ))
      ];

      security.wrappers.clash-verge = lib.mkIf config.lantian.clash-verge.tunMode {
        owner = "root";
        group = "root";
        capabilities = "cap_net_bind_service,cap_net_raw,cap_net_admin=+ep";
        source = "${lib.getExe config.lantian.clash-verge.package}";
      };

      assertions = [
        {
          assertion =
            config.lantian.clash-verge.tunMode
            ->
              config.networking.firewall.checkReversePath != true
              && config.networking.firewall.checkReversePath != "strict";
          message = ''
            {option}`lantian.clash-verge.tunMode` requires {option}`networking.firewall.checkReversePath`
            to be set to `false` or `"loose"`.
          '';
        }
      ];

      networking.firewall.checkReversePath = lib.mkIf config.lantian.clash-verge.tunMode (
        lib.mkDefault "loose"
      );

      systemd.tmpfiles.settings."clash-verge-verge-tmp"."/tmp/verge"."d" = {
        mode = "0755";
        user = "root";
        group = "root";
      };

      systemd.services.clash-verge = lib.mkIf config.lantian.clash-verge.serviceMode {
        enable = true;
        description = "Clash Verge Service Mode";
        # 官方 2.5.2 service 固定使用 /tmp/verge socket，不能开 PrivateTmp。
        serviceConfig = {
          ExecStart = "${config.lantian.clash-verge.package}/bin/clash-verge-service";
          Restart = "on-failure";
          Group = config.lantian.clash-verge.group;
          ProtectSystem = "strict";
          ReadWritePaths = [ "/tmp/verge" ];
          NoNewPrivileges = true;
          ProtectHostname = true;
          ProtectProc = "invisible";
          ProcSubset = "pid";
          SystemCallArchitectures = "native";
          PrivateMounts = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectKernelLogs = true;
          ProtectControlGroups = true;
          LockPersonality = true;
          RestrictRealtime = true;
          RuntimeDirectory = "clash-verge-rev";
          StateDirectory = "clash-verge-service";
          ProtectClock = true;
          MemoryDenyWriteExecute = true;
          RestrictSUIDSGID = false;
          RestrictNamespaces = [ "~user cgroup mnt uts" ];
          RestrictAddressFamilies = [
            "AF_INET AF_INET6 AF_NETLINK AF_PACKET AF_UNIX"
          ];
          CapabilityBoundingSet = [
            "CAP_NET_ADMIN CAP_NET_RAW CAP_SYS_ADMIN CAP_DAC_OVERRIDE CAP_SETUID CAP_SETGID CAP_CHOWN CAP_MKNOD"
          ];
          SystemCallFilter = [
            "~@aio @clock @cpu-emulation @debug @keyring @memlock @module @mount @obsolete @pkey @raw-io @reboot @sandbox @setuid @swap @timer"
            "~_sysctl acct bpf capset chroot fanotify_init fanotify_mark nfsservctl open_by_handle_at pivot_root quotactl quotactl_fd setdomainname setfsuid setfsuid32 sethostname vhangup"
          ];
          SystemCallErrorNumber = "EPERM";
        };
        wantedBy = [ "multi-user.target" ];
      };
    })
    {
      lantian.clash-verge = {
        enable = true;
        serviceMode = true;
        tunMode = true;
        autoStart = true;
      };
      # clash-verge-service 不设 RestartSec，低于全局断言下限。
      systemd.services.clash-verge.serviceConfig.RestartSec = "5s";

      networking.firewall.checkReversePath = lib.mkForce "loose";
    }
    (lib.mkIf cfg.enable {
      systemd.tmpfiles.settings."clash-verge-ltnet-compat" = {
        # L+ 不创建父目录；d 仅在缺失时兜底创建，不覆盖已有权限。
        "${vergeDataDir}"."d" = owner // {
          mode = "0700";
        };
        "${vergeProfilesDir}"."d" = owner // {
          mode = "0700";
        };
        "${vergeProfilesDir}/Merge.yaml"."L+" = owner // {
          argument = "${mergeYaml}";
          mode = "0644";
        };
        "${vergeProfilesDir}/Script.js"."L+" = owner // {
          argument = "${scriptJs}";
          mode = "0644";
        };
      };
    })
  ];

  options.lantian.clash-verge = {
    enable = lib.mkEnableOption "Clash Verge";
    package = lib.mkOption {
      type = lib.types.package;
      default = vergePackage;
      description = "The clash-verge package to use.";
    };
    serviceMode = lib.mkEnableOption "Service Mode";
    tunMode = lib.mkEnableOption "" // {
      description = ''
        Whether to set the capabilities required for TUN mode.
        Without these capabilities, Clash Verge's DNS settings will not work in TUN mode.
        When enabled, reverse path filtering will be set to loose instead of strict.
      '';
    };
    autoStart = lib.mkEnableOption "Clash Verge auto launch";
    group = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = "The group to grant access to the service socket.";
    };
  };

  options.lantian.clash-verge.ltnetCompat = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Install LTNET/dn42 compatibility overrides (Verge global Merge + Script)
        so clash-verge TUN mode coexists with the project's network design
        (LTNET 198.18.0.0/15 over ZeroTier, netns CoreDNS, networkd main-table
        precedence). Any LTNET member needs this.
      '';
    };
    user = lib.mkOption {
      type = lib.types.str;
      default = "zhyi";
      description = "Primary user whose Verge data directory receives the overrides.";
    };
  };
}
