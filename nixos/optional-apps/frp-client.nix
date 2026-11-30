{
  LT,
  config,
  lib,
  ...
}:
let
  cfg = config.lantian.frp.client;

  # One secret per server: the token is what the server already knows, so the two
  # sides of a tunnel must be listed with the same file.
  tokenSecret = name: "frp-${name}-token";
in
{
  options.lantian.frp.client = {
    enable = lib.mkEnableOption "frp client";

    proxies = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            localIP = lib.mkOption {
              type = lib.types.str;
              default = "127.0.0.1";
            };

            localPort = lib.mkOption {
              type = lib.types.port;
            };

            remotePort = lib.mkOption {
              type = lib.types.port;
              description = "Port opened on every server";
            };
          };
        }
      );
      default = { };
      description = ''
        TCP tunnels pushed to every configured server, keyed by proxy name.
        frpc runs one instance per server, so the same proxy reaches all of them.
      '';
    };

    servers = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            serverAddr = lib.mkOption {
              type = lib.types.str;
            };

            serverPort = lib.mkOption {
              type = lib.types.port;
              default = LT.port.Frp.Server;
            };

            tokenFile = lib.mkOption {
              type = lib.types.str;
              default = "common/frp.yaml";
              description = "Auth token file inside the secrets repository";
            };
          };
        }
      );
      default = { };
      description = "frp servers to proxy through, one frpc instance per entry";
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets = lib.mapAttrs' (
      name: server:
      lib.nameValuePair (tokenSecret name) {
        sopsFile = LT.secret server.tokenFile;
        # 两份 secrets 文件里的键都叫 frp-token，只有 secret 名按服务器区分。
        key = "frp-token";
      }
    ) cfg.servers;

    sops.templates = lib.mapAttrs' (
      name: _:
      lib.nameValuePair "frpc-${name}-env" {
        content = ''
          FRP_TOKEN=${config.sops.placeholder."${tokenSecret name}"}
        '';
      }
    ) cfg.servers;

    lantian.harden = lib.mapAttrs' (
      name: _:
      lib.nameValuePair "frp-frpc-${name}" {
        enable = true;
      }
    ) cfg.servers;

    services.frp.instances = lib.mapAttrs' (
      name: server:
      lib.nameValuePair "frpc-${name}" {
        enable = true;
        role = "client";
        environmentFiles = [ config.sops.templates."frpc-${name}-env".path ];
        settings = {
          inherit (server) serverAddr;
          inherit (server) serverPort;
          auth.method = "token";
          auth.token = "{{ .Envs.FRP_TOKEN }}";
          proxies = lib.mapAttrsToList (proxy: p: {
            name = proxy;
            type = "tcp";
            inherit (p) localIP localPort remotePort;
          }) cfg.proxies;
        };
      }
    ) cfg.servers;
  };
}
