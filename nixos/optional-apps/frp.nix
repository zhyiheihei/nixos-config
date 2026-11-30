{
  LT,
  config,
  lib,
  ...
}:
let
  cfg = config.lantian.frp.server;
in
{
  options.lantian.frp.server = {
    enable = lib.mkEnableOption "frp server";

    tokenFile = lib.mkOption {
      type = lib.types.str;
      default = "common/frp.yaml";
      description = "Auth token file inside the secrets repository";
    };

    dashboardVhost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Public nginx vhost of the frp dashboard, null to keep it loopback-only";
    };

    proxyPorts = lib.mkOption {
      type = lib.types.listOf lib.types.port;
      default = [ ];
      description = ''
        TCP ports frps opens for the `remotePort` of proxies registered by clients.
        frps cannot derive them from its own configuration, so they are listed here
        to be opened in the WAN zone.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.frp.instances.frps = {
      enable = true;
      role = "server";
      environmentFiles = [ config.sops.templates.frp-env.path ];
      settings = {
        bindAddr = "::";
        bindPort = LT.port.Frp.Server;
        webServer.addr = "127.0.0.1";
        webServer.port = LT.port.Frp.Dashboard;
        auth.token = "{{ .Envs.FRP_TOKEN }}";
      };
    };

    lantian.harden.frp-frps.enable = true;

    lantian.firewall.zones = lib.mkMerge (
      [ { WAN.tcpPorts."${LT.portStr.Frp.Server}".type = "local"; } ]
      ++ map (port: { WAN.tcpPorts."${toString port}".type = "local"; }) cfg.proxyPorts
      ++ lib.optional (cfg.dashboardVhost != null) {
        LAN.tcpPorts."${LT.portStr.Frp.Dashboard}".type = "local";
        LTNET.tcpPorts."${LT.portStr.Frp.Dashboard}".type = "local";
      }
    );

    lantian.nginxVhosts = lib.optionalAttrs (cfg.dashboardVhost != null) {
      ${cfg.dashboardVhost} = {
        locations."/" = {
          enableBasicAuth = true;
          proxyPass = "http://127.0.0.1:${LT.portStr.Frp.Dashboard}";
          proxyWebsockets = true;
        };
        sslCertificate = "lets-encrypt-zhyi.xin";
        noIndex.enable = true;
      };
    };

    sops.secrets.frp-token.sopsFile = LT.secret cfg.tokenFile;
    sops.templates.frp-env.content = ''
      FRP_TOKEN=${config.sops.placeholder.frp-token}
    '';
  };
}
