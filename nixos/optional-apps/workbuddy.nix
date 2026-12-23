{
  LT,
  config,
  pkgs,
  ...
}:
let
  dataDir = "/var/lib/workbuddy";
  ctrlDir = "${dataDir}/ctrl";

  # 面板只认 docker CLI，podman 的 Docker 兼容层在两处行为不同，靠这个垫片
  # （容器内 PATH 优先于镜像自带的 /usr/local/bin/docker）补齐：
  #
  # · restart：兼容层先 stop 容器，oci-containers 的 unit 于是执行 ExecStop 把
  #   容器删掉，兼容层紧接着的 start 找不到容器，上游永久停在 inactive
  #   （2026-12-23 实测，`docker restart workbuddy2api` 后 unit 直接 deactivated）。
  #   这里改成写一个触发文件，由宿主 workbuddy-container-control 按容器名
  #   `systemctl restart podman-<名>.service`，并等新容器起来再返回。
  #   stop/kill/rm/compose 的子命令同样会被拒绝：容器生命周期归 NixOS。
  # · logs：兼容层按容器 TZ 输出 `+08:00` 偏移，而面板的日志解析按 Docker 的
  #   `...Z`（UTC）写的，账号回填因此解析出 0 行（实测 lines=17 parsed=0）。
  #   这里把前缀统一换算成 UTC。
  dockerShim = pkgs.writeTextFile {
    name = "workbuddy-docker-shim";
    executable = true;
    text = ''
      #!/bin/sh
      real=/usr/local/bin/docker

      case "$1" in
        restart)
          name=$2
          case "$name" in
            ""|-*|*[!A-Za-z0-9_.-]*)
              echo "workbuddy: 容器名不合法: $name" >&2
              exit 1
              ;;
          esac
          before=$("$real" inspect --format '{{.Id}}' "$name" 2>/dev/null)
          mkdir -p /opt/workbuddy/ctrl/restart || exit 1
          : > "/opt/workbuddy/ctrl/restart/$name.$$" || exit 1
          n=0
          while [ "$n" -lt 60 ]; do
            now=$("$real" inspect --format '{{.Id}}' "$name" 2>/dev/null)
            status=$("$real" inspect --format '{{.State.Status}}' "$name" 2>/dev/null)
            if [ -n "$now" ] && [ "$now" != "$before" ] && [ "$status" = running ]; then
              echo "$name"
              exit 0
            fi
            sleep 1
            n=$((n + 1))
          done
          echo "workbuddy: $name 未在 60 秒内重启，查 systemctl status podman-$name.service" >&2
          exit 1
          ;;
        logs)
          "$real" "$@" 2>&1 | python3 -c '
      import datetime, re, sys

      prefix = re.compile(
          rb"^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d+))?([+-]\d{2}:\d{2}) ")
      out = sys.stdout.buffer
      for line in sys.stdin.buffer:
          m = prefix.match(line)
          if m:
              head = m.group(1).decode()
              frac = (m.group(2) or b"").decode()
              try:
                  dt = datetime.datetime.fromisoformat(head + m.group(3).decode())
              except ValueError:
                  dt = None
              if dt is not None:
                  stamp = dt.astimezone(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S")
                  if frac:
                      stamp += "." + frac[:6].ljust(6, "0")
                  line = stamp.encode() + b"Z " + line[m.end():]
          out.write(line)
      '
          ;;
        stop|start|kill|rm|pause|unpause|create|run)
          echo "workbuddy: 容器由 NixOS 声明式管理，拒绝 $1；请用 systemctl $1 podman-$2.service" >&2
          exit 1
          ;;
        compose)
          case "$2" in
            up|down|start|stop|restart|kill|rm|build|create)
              echo "workbuddy: 容器由 NixOS 声明式管理，拒绝 docker compose $2；升级走 nixos-rebuild（镜像由 io.containers.autoupdate 跟进）" >&2
              exit 1
              ;;
          esac
          exec "$real" "$@"
          ;;
        *)
          exec "$real" "$@"
          ;;
      esac
    '';
  };
in
{
  # 数据根布局跟随上游 docker-compose.full.yml：
  #   manager/            管理端数据库与日志
  #   workbuddy2api/      上游 config.json、auths/、data/
  # 两容器共享 auths/ 与 config.json，属主统一 10001（上游镜像固定 uid）。
  systemd.tmpfiles.settings.workbuddy = {
    "${dataDir}"."d" = {
      mode = "0700";
      user = "10001";
      group = "10001";
    };
    "${dataDir}/manager"."d" = {
      mode = "0700";
      user = "10001";
      group = "10001";
    };
    "${dataDir}/workbuddy2api"."d" = {
      mode = "0700";
      user = "10001";
      group = "10001";
    };
    "${dataDir}/workbuddy2api/auths"."d" = {
      mode = "0700";
      user = "10001";
      group = "10001";
    };
    "${dataDir}/workbuddy2api/data"."d" = {
      mode = "0700";
      user = "10001";
      group = "10001";
    };
    # 面板 -> 宿主的容器控制通道（见 dockerShim 与 workbuddy-container-control）。
    "${ctrlDir}"."d" = {
      mode = "0700";
      user = "10001";
      group = "10001";
    };
    "${ctrlDir}/restart"."d" = {
      mode = "0700";
      user = "10001";
      group = "10001";
    };
  };

  # 管理员账号固定为 admin，密码走统一凭据（WB_ADMIN_PASSWORD 仅首启生效）。
  sops.templates.workbuddy-env.content = ''
    WB_ADMIN_PASSWORD=${config.sops.placeholder.default-pw}
  '';

  virtualisation.oci-containers.containers = {
    workbuddy-manager = {
      image = "ghcr.io/ithtelab/workbuddy-manager:latest";
      labels."io.containers.autoupdate" = "registry";
      ports = [ "127.0.0.1:${LT.portStr.WorkBuddy}:7864" ];
      environment = {
        TZ = config.time.timeZone;
        WB_DATA_DIR = "/opt/workbuddy/manager";
        WB_AUTH_DIR = "/opt/workbuddy/workbuddy2api/auths";
        WB_UPSTREAM_CONFIG = "/opt/workbuddy/workbuddy2api/config.json";
        WB2API_BASE = "http://workbuddy2api:7863";
        WB2API_CONTAINER = "workbuddy2api";
        WB_TRUST_PROXY = "1";
        PUID = "10001";
        PGID = "10001";
        # 与镜像默认 PATH 相同，只在最前面插入 dockerShim。
        PATH = "/opt/wb-shim:/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin";
      };
      environmentFiles = [ config.sops.templates.workbuddy-env.path ];
      # 以容器用户启动：入口脚本以 root 起时会用 su-exec 降权，而 su-exec 会把
      # 补充组重建成只有 10001，socket 的 podman 组就丢了。绕开降权后 keep-groups
      # 带进来的组才能留到面板进程上。
      user = "10001:10001";
      # 上游面板按 Docker 部署设计：账号回填走 `docker logs`，其余上游运维动作也
      # 走 docker CLI（镜像内自带）。挂 podman 的 Docker 兼容 socket 才能补上这条
      # 控制通道，否则界面一直报「读不到 docker」。
      volumes = [
        "${dataDir}:/opt/workbuddy"
        "/run/podman/podman.sock:/var/run/docker.sock"
        "${dockerShim}:/opt/wb-shim/docker:ro"
      ];
      networks = [ "workbuddy_nw" ];
      extraOptions = [
        "--ip=172.19.0.2"
        "--add-host=workbuddy2api:172.19.0.3"
        # socket 属 root:podman 0660，而面板以镜像内 uid 10001 运行。keep-groups
        # 把 podman 进程的补充组（由 unit 的 SupplementaryGroups 提供）带进容器，
        # 免得在求值期写死 podman 组的数字 gid（各主机由 gid-map 自行分配）。
        "--group-add=keep-groups"
        # 与镜像内 HEALTHCHECK 同参数；--sdnotify=healthy 要求 run 命令行
        # 显式设置 healthcheck（podman 不回读镜像定义）。
        "--health-cmd=curl -fsS http://127.0.0.1:7864/api/healthz"
        "--health-interval=30s"
        "--health-start-period=10s"
      ];
      # 管理端健康通过后再放行上游单元。
      podman.sdnotify = "healthy";
    };

    workbuddy2api = {
      image = "ghcr.io/ithtelab/workbuddy2api:latest";
      labels."io.containers.autoupdate" = "registry";
      ports = [ "127.0.0.1:${LT.portStr.WorkBuddy2API}:7863" ];
      environment.TZ = config.time.timeZone;
      # 上游镜像 ENTRYPOINT 已带 -config /app/config.json，必须整条覆盖，
      # 不能只改 command（会被追加成重复参数，读的还是镜像内示例配置）。
      entrypoint = "/app/wb2api";
      cmd = [
        "-config"
        "/conf/config.json"
      ];
      workdir = "/conf";
      volumes = [ "${dataDir}/workbuddy2api:/conf" ];
      networks = [ "workbuddy_nw" ];
      extraOptions = [ "--ip=172.19.0.3" ];
    };
  };

  systemd.services = {
    # 自定义网络禁用 Podman DNS 插件（aardvark 与本机权威解析冲突，同
    # pterodactyl_wings 的处理），容器互通走 add-host 钉静态 IP。
    workbuddy-network = {
      description = "Create the WorkBuddy container network without the Podman DNS plugin";
      wantedBy = [ "multi-user.target" ];
      before = [
        "podman-workbuddy-manager.service"
        "podman-workbuddy2api.service"
      ];
      requiredBy = [
        "podman-workbuddy-manager.service"
        "podman-workbuddy2api.service"
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        ${pkgs.podman}/bin/podman network exists workbuddy_nw ||
          ${pkgs.podman}/bin/podman network create --disable-dns --subnet 172.19.0.0/16 --gateway 172.19.0.1 workbuddy_nw
      '';
    };

    # 让 keep-groups 有 podman 组可带：组名在运行时解析，不依赖固定 gid。
    "podman-workbuddy-manager".serviceConfig.SupplementaryGroups = [ "podman" ];

    # dockerShim 的 restart 只落一个触发文件；真正重启容器单元的在这里。
    workbuddy-container-control = {
      description = "Restart WorkBuddy containers requested by the panel";
      serviceConfig = {
        Type = "oneshot";
        RuntimeMaxSec = 300;
      };
      script = ''
        for trigger in "${ctrlDir}/restart/"*; do
          [ -e "$trigger" ] || continue
          name=$(basename "$trigger")
          rm -f "$trigger"
          base=$(printf '%s' "$name" | cut -d. -f1)
          case "$base" in
            ""|*[!A-Za-z0-9_.-]*)
              echo "ignoring invalid container name: $name" >&2
              continue
              ;;
          esac
          ${config.systemd.package}/bin/systemctl restart "podman-$base.service" ||
            echo "failed to restart podman-$base.service" >&2
        done
      '';
    };

    # 上游依赖管理端首启生成的 config.json 与 auths/、data/ 目录。
    "podman-workbuddy2api" = {
      after = [ "podman-workbuddy-manager.service" ];
      wants = [ "podman-workbuddy-manager.service" ];
    };
  };

  systemd.paths.workbuddy-container-control = {
    wantedBy = [ "multi-user.target" ];
    pathConfig = {
      DirectoryNotEmpty = "${ctrlDir}/restart";
      Unit = "workbuddy-container-control.service";
    };
  };

  lantian.nginxVhosts."workbuddy.${config.networking.hostName}.zhyi.xin" = {
    locations."/" = {
      proxyPass = "http://127.0.0.1:${LT.portStr.WorkBuddy}";
      proxyWebsockets = true;
      proxyNoTimeout = true;
    };
    # 管理端持有全部账号凭据，仅内网可达；如需公网访问，加入 home-edge.nix 的
    # publicServices 并登记 helpers/constants/public-sites.nix。
    accessibleBy = "private";
    sslCertificate = "lets-encrypt-${config.networking.hostName}.zhyi.xin";
    noIndex.enable = true;
  };

  # OpenAI 兼容上游，供跨主机 CLIProxyAPI（hostdare）等 LTNET 内调用方使用。
  lantian.nginxVhosts."workbuddy2api.${config.networking.hostName}.zhyi.xin" = {
    locations."/" = {
      proxyPass = "http://127.0.0.1:${LT.portStr.WorkBuddy2API}";
      proxyNoTimeout = true;
    };
    accessibleBy = "private";
    sslCertificate = "lets-encrypt-${config.networking.hostName}.zhyi.xin";
    noIndex.enable = true;
  };
}
