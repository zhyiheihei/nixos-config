{
  config,
  LT,
  ...
}:
{
  sops.secrets.magpie-web-key = {
    sopsFile = LT.secret "magpie.yaml";
    key = "MAGPIE_WEB_KEY";
  };

  sops.templates.magpie-env.content = ''
    MAGPIE_WEB_KEY=${config.sops.placeholder.magpie-web-key}
  '';

  virtualisation.oci-containers.containers.magpie = {
    image = "ghcr.io/yetone/magpie:latest";
    labels."io.containers.autoupdate" = "registry";
    ports = [
      "127.0.0.1:${LT.portStr.Magpie.Gateway}:3425"
      "127.0.0.1:${LT.portStr.Magpie.Web}:3430"
    ];
    volumes = [ "/var/lib/magpie:/config" ];
    environment = {
      TZ = config.time.timeZone;
      MAGPIE_ADDR = "0.0.0.0:3425";
      MAGPIE_PUBLIC_URL = "https://magpie.${config.networking.hostName}.zhyi.xin";
    };
    environmentFiles = [ config.sops.templates.magpie-env.path ];
    cmd = [
      "web"
      "--addr"
      "0.0.0.0:3430"
      "--no-open"
    ];
  };

  systemd.tmpfiles.settings.magpie = {
    "/var/lib/magpie"."d" = {
      mode = "0700";
      user = "65532";
      group = "65532";
    };
  };

  systemd.services.podman-magpie = {
    after = [ "sops-install-secrets.service" ];
    wants = [ "sops-install-secrets.service" ];
  };

  lantian.localVhosts.magpie = {
    locations."/" = {
      proxyPass = "http://127.0.0.1:${LT.portStr.Magpie.Web}";
      proxyWebsockets = true;
      proxyNoTimeout = true;
    };
  };
}
