{
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ../../nixos/minimal.nix
    ../../nixos/optional-apps/ncps-client.nix
    ./hardware-configuration.nix
  ];

  environment.etc.securetty.text = lib.mkForce ''
    ttyS2
  '';

  networking.wireless = {
    enable = true;
    networks."moli-1004-iot".psk = "88888888";
  };

  systemd.services.wpa_supplicant.serviceConfig = {
    Restart = "always";

    RestartSec = "5s";

    ProcSubset = lib.mkForce "all";
    SystemCallErrorNumber = lib.mkForce "EPERM";
    PrivateDevices = lib.mkForce false;
    RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
      "AF_NETLINK"
      "AF_PACKET"
    ];
  };
  lantian.harden.wpa_supplicant = {
    enable = "network";
    enableConfinement = false;
  };

  systemd.services.taishanpi-ssh-host-keys = {
    description = "Generate persistent SSH host keys if missing";
    wantedBy = [ "multi-user.target" ];
    before = [ "sshd.service" ];
    after = [ "nix.mount" ];
    requires = [ "nix.mount" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    path = [ pkgs.openssh ];
    script = ''
      install -d -m 700 /nix/persistent/etc/ssh
      # 镜像里预置的是 0 字节占位文件，只判 -f 会让这里永远跳过，导致 sshd 与 sops 都没有 ed25519 主机钥匙。
      if ! grep -qs "PRIVATE KEY" /nix/persistent/etc/ssh/ssh_host_ed25519_key; then
        rm -f /nix/persistent/etc/ssh/ssh_host_ed25519_key /nix/persistent/etc/ssh/ssh_host_ed25519_key.pub
        ssh-keygen -q -t ed25519 -N "" -C "" \
          -f /nix/persistent/etc/ssh/ssh_host_ed25519_key
      fi
      if ! grep -qs "PRIVATE KEY" /nix/persistent/etc/ssh/ssh_host_rsa_key; then
        rm -f /nix/persistent/etc/ssh/ssh_host_rsa_key /nix/persistent/etc/ssh/ssh_host_rsa_key.pub
        ssh-keygen -q -t rsa -b 4096 -N "" -C "" \
          -f /nix/persistent/etc/ssh/ssh_host_rsa_key
      fi
      if ! grep -qs "PRIVATE KEY" /nix/persistent/etc/ssh/ssh_host_mldsa44_ed25519_key; then
        rm -f /nix/persistent/etc/ssh/ssh_host_mldsa44_ed25519_key /nix/persistent/etc/ssh/ssh_host_mldsa44_ed25519_key.pub
        ssh-keygen -q -t mldsa44-ed25519 -N "" -C "" \
          -f /nix/persistent/etc/ssh/ssh_host_mldsa44_ed25519_key
      fi
    '';
  };

  systemd.network.networks."10-taishanpi-wlan" = {
    matchConfig.Name = "wlan0";
    networkConfig = {
      DHCP = "ipv4";
      IPv6AcceptRA = true;
    };
  };

  networking.networkmanager.enable = lib.mkForce false;

  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
  };

}
