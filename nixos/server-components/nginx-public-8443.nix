{ config, lib, ... }:
let
  cfg = config.lantian.nginxPublicHttps;

  withPublicHttps =
    v:
    let
      vhost = v._config;
      baseListen = vhost.listen;
      existing = baseListen.content or baseListen;
      hasTLS = lib.any (l: lib.elem "ssl" (l.extraParameters or [ ])) existing;
    in
    if hasTLS then
      vhost
      // {
        listen = existing ++ [
          {
            addr = "0.0.0.0";
            port = cfg.port;
            extraParameters = [ "ssl" ];
          }
        ];
      }
    else
      vhost;
in
{
  options.lantian.nginxPublicHttps = {
    enable = lib.mkEnableOption "an additional public HTTPS listener on every TLS vhost";
    port = lib.mkOption {
      type = lib.types.port;
      default = 8443;
    };
  };

  config = lib.mkIf cfg.enable {
    services.nginx.virtualHosts = lib.mkForce (lib.mapAttrs (_: withPublicHttps) config.lantian.nginxVhosts);
  };
}
