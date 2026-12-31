{
  LT,
  config,
  pkgs,
  ...
}:
let
  dataDir = "/var/lib/workbuddy";

  composeFile = pkgs.writeText "workbuddy-upstream-docker-compose.yml" ''
    services:
      workbuddy2api:
        image: ghcr.io/ithtelab/workbuddy2api:latest
        container_name: workbuddy2api
        restart: unless-stopped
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
  # 纯上游节点：只有 workbuddy2api，不跑管理端。管理端在 chromebox，
  # 通过 workbuddy2api.<主机>.zhyi.xin 把这个实例登记为上游分组。
  # 数据布局与管理端部署一致：workbuddy2api/ 下放 config.json、auths/、data/，
  # 属主统一 10001（上游镜像固定 uid）。
  systemd.tmpfiles.settings.workbuddy = {
    "${dataDir}"."d" = {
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

  systemd.services = {
    workbuddy = {
      description = "WorkBuddy upstream (Docker Compose)";
      wantedBy = [ "multi-user.target" ];
      after = [
        "docker.service"
        "docker.socket"
      ];
      requires = [
        "docker.service"
        "docker.socket"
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
      description = "Update WorkBuddy upstream Docker image and container";
      after = [
        "docker.service"
        "docker.socket"
      ];
      requires = [
        "docker.service"
        "docker.socket"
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

  # OpenAI 兼容上游：管理端按这个私有地址登记本实例，账号池留在本机。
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
