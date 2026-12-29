{
  LT,
  config,
  pkgs,
  ...
}:
let
  dataDir = "/var/lib/workbuddy";

  composeFile = pkgs.writeText "workbuddy-docker-compose.yml" ''
    services:
      workbuddy-manager:
        image: ghcr.io/ithtelab/workbuddy-manager:latest
        container_name: workbuddy-manager
        restart: unless-stopped
        env_file:
          - ${config.sops.templates.workbuddy-env.path}
        environment:
          TZ: ${config.time.timeZone}
          WB_DATA_DIR: /opt/workbuddy/manager
          WB_AUTH_DIR: /opt/workbuddy/workbuddy2api/auths
          WB_UPSTREAM_CONFIG: /opt/workbuddy/workbuddy2api/config.json
          WB2API_CONFIG_MOUNT: directory
          WB2API_BASE: http://workbuddy2api:7863
          WB2API_CONTAINER: workbuddy2api
          WB_TRUST_PROXY: "1"
          PUID: "10001"
          PGID: "10001"
        volumes:
          - ${dataDir}:/opt/workbuddy
          - /run/docker.sock:/var/run/docker.sock
        ports:
          - "127.0.0.1:${LT.portStr.WorkBuddy}:7864"
        healthcheck:
          test: ["CMD", "curl", "-fsS", "http://127.0.0.1:7864/api/healthz"]
          interval: 30s
          timeout: 5s
          retries: 3
          start_period: 10s

      workbuddy2api:
        image: ghcr.io/ithtelab/workbuddy2api:latest
        container_name: workbuddy2api
        restart: unless-stopped
        depends_on:
          workbuddy-manager:
            condition: service_healthy
        environment:
          TZ: ${config.time.timeZone}
        working_dir: /conf
        entrypoint: ["/app/wb2api", "-config", "/conf/config.json"]
        volumes:
          - ${dataDir}/workbuddy2api:/conf
        ports:
          - "127.0.0.1:${LT.portStr.WorkBuddy2API}:7863"
  '';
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
  };

  # 管理员账号固定为 admin，密码走统一凭据（WB_ADMIN_PASSWORD 仅首启生效）。
  sops.templates.workbuddy-env.content = ''
    WB_ADMIN_PASSWORD=${config.sops.placeholder.default-pw}
  '';

  # 其他 chromebox 容器仍由 Podman 的 oci-containers 管理，backend 是全局选项，
  # 因此 WorkBuddy 单独用 Docker Compose 运行，避免把整台机器的容器迁移到 Docker。
  systemd.services = {
    workbuddy = {
      description = "WorkBuddy manager and upstream (Docker Compose)";
      wantedBy = [ "multi-user.target" ];
      after = [
        "docker.service"
        "docker.socket"
        "sops-install-secrets.service"
        "podman-metacubexd.service"
      ];
      requires = [
        "docker.service"
        "docker.socket"
      ];
      wants = [
        "sops-install-secrets.service"
        "podman-metacubexd.service"
      ];
      path = [
        config.virtualisation.docker.package
        pkgs.docker-compose
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        TimeoutStartSec = 0;
        ExecStop = "${pkgs.docker-compose}/bin/docker-compose --project-name workbuddy --file ${composeFile} stop";
      };
      script = ''
        ${pkgs.docker-compose}/bin/docker-compose \
          --project-name workbuddy \
          --file ${composeFile} \
          up -d --remove-orphans
      '';
    };

    workbuddy-docker-update = {
      description = "Update WorkBuddy Docker images and containers";
      after = [
        "docker.service"
        "docker.socket"
        "sops-install-secrets.service"
        "podman-metacubexd.service"
      ];
      requires = [
        "docker.service"
        "docker.socket"
      ];
      wants = [
        "sops-install-secrets.service"
        "podman-metacubexd.service"
      ];
      path = [
        config.virtualisation.docker.package
        pkgs.docker-compose
      ];
      serviceConfig = {
        Type = "oneshot";
        TimeoutStartSec = 0;
      };
      script = ''
        for attempt in 1 2 3; do
          if ${pkgs.docker-compose}/bin/docker-compose \
            --project-name workbuddy \
            --file ${composeFile} \
            pull --quiet
          then
            break
          fi
          if [ "$attempt" = 3 ]; then
            exit 1
          fi
          echo "workbuddy: image pull failed (attempt $attempt), retrying" >&2
          sleep 20
        done
        ${pkgs.docker-compose}/bin/docker-compose \
          --project-name workbuddy \
          --file ${composeFile} \
          up -d --remove-orphans
      '';
    };
  };

  systemd.timers.workbuddy-docker-update = {
    wantedBy = [ "timers.target" ];
    partOf = [ "workbuddy-docker-update.service" ];
    timerConfig = {
      OnCalendar = "daily";
      RandomizedDelaySec = "900";
      Persistent = true;
      Unit = "workbuddy-docker-update.service";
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
