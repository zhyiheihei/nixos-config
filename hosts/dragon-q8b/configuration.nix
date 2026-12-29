{
  lib,
  LT,
  pkgs,
  inputs,
  ...
}:
{
  imports = [
    ../../nixos/server.nix

    ./hardware-configuration.nix

    inputs.venus-nixos.nixosModules.reDroid

    ../../nixos/optional-apps/ncps-client.nix
    ../../nixos/optional-apps/redroid.nix
  ];

  lantian.redroid.image = "localhost/mytos/a1:A1_local";
  lantian.redroid.dataDir = "/nix/persistent/var/lib/mytos/a1";

  virtualisation.oci-containers.containers.redroid = {
    entrypoint = lib.mkForce "/mftos/busybox";
    cmd = lib.mkOverride 40 [
      "sh"
      "/mftos/init.sh"
      "androidboot.dobox_tag=mytos-a1"
      "androidboot.dobox_width=720"
      "androidboot.dobox_height=1280"
      "androidboot.dobox_dpi=320"
      "androidboot.dobox_fps=60"
      "androidboot.dobox_c2=4"
      "androidboot.selinux=permissive"
      "ro.setupwizard.mode=DISABLED"
      "qemu=1"
      "androidboot.use_memfd=1"
    ];
    volumes = lib.mkForce [ "/nix/persistent/var/lib/mytos/a1:/data:rw,rprivate" ];
    devices = [
      "/dev/dri"
      "/dev/dma_heap"
      "/dev/video0"
      "/dev/video1"
    ];
    networks = [ "bridge" ];
    tmpFs = lib.mkForce {
      "/run" = [ "mode=0755" ];
      "/dev/socket" = [ "mode=0755" ];
      "/mnt" = [
        "rw"
        "nosuid"
        "nodev"
        "mode=0755"
      ];
      "/metadata" = [
        "rw"
        "nosuid"
        "nodev"
        "mode=0755"
      ];
      "/linkerconfig" = [
        "rw"
        "mode=0755"
      ];
      "/apex" = [
        "rw"
        "mode=0755"
      ];
      "/debug_ramdisk" = [
        "rw"
        "nosuid"
        "nodev"
        "mode=0755"
      ];
      "/second_stage_resources" = [
        "rw"
        "mode=0755"
      ];
    };
    extraOptions = lib.mkForce [
      "--pids-limit=16384"
      "--memory=4g"
      "--cpus=4"
      "--security-opt=label=disable"
      "--security-opt=seccomp=unconfined"
      "--cgroupns=private"
      "--pid=private"
      "--no-hosts"
      "--dns=none"
    ];
  };

  # Same reDroid hardware overlay as venus (Codec2 HAL, gralloc NV12, custom lmkd),
  # and the venus config for the container itself (cmd, 120fps, Mesa, spoof).
  lantian.redroid.hardwareDir = inputs.venus-nixos + "/nixos/venus-redroid-hw";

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

  zramSwap.enable = lib.mkForce false;
  swapDevices = [
    {
      device = "/nix/swap/swapfile";
      size = 4096;
    }
  ];
}
