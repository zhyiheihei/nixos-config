_: {
  systemd.targets.media-automation = {
    description = "OPI5P media automation stack";
    wantedBy = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "/nix/persistent/var/lib/media-automation/ready";
    after = [ "postgresql.service" ];
  };

  systemd.tmpfiles.settings."media-storage" = {
    "/mnt/storage".d = {
      mode = "755";
      user = "root";
      group = "root";
    };
    "/mnt/storage/downloads".d = {
      mode = "755";
      user = "zhyi";
      group = "users";
    };
    "/mnt/storage/media-radarr".d = {
      mode = "755";
      user = "zhyi";
      group = "users";
    };
    "/mnt/storage/media-sonarr".d = {
      mode = "755";
      user = "zhyi";
      group = "users";
    };
  };

  systemd.tmpfiles.settings.media-automation = {
    "/nix/persistent/var/lib/media-automation".d = {
      mode = "0700";
      user = "root";
      group = "root";
    };

    "/nix/persistent/var/lib/postgresql" = {
      d = {
        mode = "0700";
        user = "postgres";
        group = "postgres";
      };
    };
  };

}
