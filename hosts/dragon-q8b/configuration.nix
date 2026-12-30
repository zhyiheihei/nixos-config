{
  lib,
  LT,
  pkgs,
  ...
}:
{
  imports = [
    ../../nixos/server.nix
    ../../nixos/optional-apps/wgmesh-link-selfheal.nix

    ./hardware-configuration.nix

    ../../nixos/optional-apps/ncps-client.nix
    ../../nixos/optional-apps/redroid.nix
    ../../nixos/optional-apps/myt-panel-sdk.nix
  ];

  lantian.backup = {
    enable = true;
    resticRepos = [ "home" ];
  };

  hardware.deviceTree.name = "qcom/sc8280xp-radxa-dragon-q8b.dtb";

  boot.loader.grub.enable = lib.mkForce false;
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = lib.mkForce true;

  disabledModules = [
    ../../nixos/minimal-components/boot-params.nix
  ];

  security.lsm = [ "selinux" ];
  boot.kernelModules = lib.mkOverride 40 [
    "af_key"
    "ip_tables"
    "iptable_filter"
    "iptable_mangle"
    "iptable_nat"
    "ip6_tables"
    "ip6table_filter"
    "ip6table_mangle"
  ];

  boot.kernelParams = [
    "clk_ignore_unused"
    "pd_ignore_unused"
    "console=ttyMSM0,115200n8"
    "earlycon"
    "firmware_class.path=/lib/firmware"
  ];

  hardware.enableRedistributableFirmware = true;

  boot.supportedFilesystems.zfs = lib.mkForce false;

  boot.initrd.extraFirmwarePaths = [
    "qcom/a660_sqe.fw.zst"
    "qcom/a660_gmu.bin.zst"
    "qcom/sc8280xp/LENOVO/21BX/qcdxkmsuc8280.mbn.zst"
    "qcom/sc8280xp/qcdxkmsuc8280.mbn.zst"
  ];

  environment.systemPackages = with pkgs; [
    qrtr
    alsa-ucm-conf
  ];

  systemd.network.netdevs.bond0 = {
    netdevConfig = {
      Kind = "bond";
      Name = "bond0";
      MACAddress = "88:12:4e:00:03:54";
    };
    bondConfig = {
      Mode = "802.3ad";
      TransmitHashPolicy = "layer3+4";
      LACPTransmitRate = "fast";
      MIIMonitorSec = "100ms";
    };
  };

  systemd.network.networks.eth0 = {
    matchConfig.PermanentMACAddress = "88:12:4e:00:03:54";
    networkConfig.Bond = "bond0";
  };

  systemd.network.networks.eth1 = {
    matchConfig.PermanentMACAddress = "88:12:4e:00:03:55";
    networkConfig.Bond = "bond0";
  };

  systemd.network.networks.bond0 = {
    matchConfig.Name = "bond0";
    address = [ "${LT.this.interconnect.IPv4}/24" ];
    dns = [ "192.168.0.1" ];
    domains = [ "zhyi.xin" ];
    networkConfig.IPv6AcceptRA = "yes";
    routes = [
      {
        Destination = "0.0.0.0/0";
        Gateway = "192.168.0.1";
      }
    ];
  };
  networking.networkmanager.enable = lib.mkForce false;

  systemd.targets.network-online.wants = [ "systemd-networkd-wait-online@bond0.service" ];

  lantian.firewall.zones = {
    LAN.ports."5555".type = "local";
    LTNET.ports."5555".type = "local";
  };

  lantian.redroid.startRtc = true;

  # 本机 A1 云机的 panel host SDK，由 opi5p 的单点 MCP 聚合
  lantian.myt-panel-sdk = {
    enable = true;
    listenAddress = "0.0.0.0";
    devices = [
      {
        id = "mftos-a1-dragon-q8b";
        name = "a1-dragon-q8b";
        ip = "127.0.0.1";
        local = true;
      }
    ];
  };

  zramSwap.enable = lib.mkForce false;
  swapDevices = [
    {
      device = "/nix/swap/swapfile";
      size = 4096;
    }
  ];
}
