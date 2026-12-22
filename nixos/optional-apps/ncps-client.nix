{ LT, lib, ... }:
{
  nix.settings = {
    connect-timeout = lib.mkForce 300;
    http-connections = 6;
    substituters = lib.mkBefore [ "http://192.168.0.56:${LT.portStr.Ncps}" ];
  };
}
