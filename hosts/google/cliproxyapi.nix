{
  config,
  lib,
  pkgs,
  LT,
  ...
}:
{
  systemd.services.cliproxyapi = {
    description = "CLIProxyAPI (Codex gateway)";
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];

    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.llm-agents.cli-proxy-api} --config ${
        config.sops.templates.cliproxyapi-google-config.path
      }";
      Restart = "always";
      RestartSec = "3";

      StateDirectory = "cliproxyapi";
      WorkingDirectory = "/var/lib/cliproxyapi";

      User = "cliproxyapi";
      Group = "cliproxyapi";
    };

    # The control panel asset is downloaded next to the config file by default;
    # keep it in the state directory since the config lives under /run.
    environment.MANAGEMENT_STATIC_PATH = "/var/lib/cliproxyapi/static";
  };

  users.users.cliproxyapi = {
    group = "cliproxyapi";
    isSystemUser = true;
  };
  users.groups.cliproxyapi = { };

  lantian.localVhosts.cliproxyapi.locations = {
    "/" = {
      proxyPass = "http://127.0.0.1:${LT.portStr.CLIProxyAPI}";
      proxyNoTimeout = true;
      proxyOverrideHost = "localhost";
    };
    "= /".return = "302 /management.html";
  };
}
