{
  config,
  LT,
  pkgs,
  ...
}:
let
  version = "4.1.5";
  port = LT.port.Mower;
  dataDir = "/var/lib/arknights-mower";
  image = "localhost/arknights-mower:${version}";
  proxy = "http://${LT.this.interconnect.IPv4}:7892";
  token = "mower";

  src = pkgs.fetchFromGitHub {
    owner = "ArkMowers";
    repo = "arknights-mower";
    rev = "v${version}";
    hash = "sha256-MEPT7SPmRxFNrZems18mCKU0t4nC44QnVuOtxNGaSCs=";
  };
in
{
  systemd.tmpfiles.settings.arknights-mower = {
    "${dataDir}/data"."d" = {
      mode = "0750";
    };
    "${dataDir}/MAA"."d" = {
      mode = "0750";
    };
    "${dataDir}/tmp"."d" = {
      mode = "0700";
    };
  };

  systemd.services.arknights-mower-image = {
    description = "Build Arknights Mower container image";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    environment = {
      TMPDIR = "${dataDir}/tmp";
      HTTP_PROXY = proxy;
      HTTPS_PROXY = proxy;
      http_proxy = proxy;
      https_proxy = proxy;
      NO_PROXY = "localhost,127.0.0.1,::1,192.168.0.0/16";
      no_proxy = "localhost,127.0.0.1,::1,192.168.0.0/16";
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      TimeoutStartSec = "2h";
      Restart = "on-failure";
      RestartSec = "1min";
    };
    script = ''
      if ${pkgs.podman}/bin/podman image exists ${image}; then
        exit 0
      fi
      ${pkgs.podman}/bin/podman build --layers -t ${image} -f ${src}/docker/Dockerfile ${src}
    '';
  };

  virtualisation.oci-containers.containers.arknights-mower = {
    inherit image;
    pull = "never";
    labels."io.containers.autoupdate" = "disabled";
    ports = [ "127.0.0.1:${toString port}:58000" ];
    volumes = [
      "${dataDir}/data:/mower-data"
      "${dataDir}/MAA:/MAA"
      "/dev/bus/usb:/dev/bus/usb"
    ];
    environment = {
      TZ = config.time.timeZone;
      MOWER_PORT = "58000";
      MOWER_TOKEN = token;
      HTTP_PROXY = proxy;
      HTTPS_PROXY = proxy;
      NO_PROXY = "localhost,127.0.0.1,::1,192.168.0.0/16";
    };
    extraOptions = [ "--device-cgroup-rule=c 189:* rmw" ];
  };

  systemd.services.podman-arknights-mower = {
    requires = [ "arknights-mower-image.service" ];
    after = [ "arknights-mower-image.service" ];
  };

  lantian.localVhosts.mower = {
    locations."/" = {
      proxyPass = "http://127.0.0.1:${toString port}";
      proxyWebsockets = true;
      enableOAuth = true;
      extraConfig = ''
        proxy_set_header token "${token}";
      '';
    };
  };
}
