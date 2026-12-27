{
  config,
  LT,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ../../nixos/hardware/lvm.nix
    ../../nixos/hardware/smart.nix
    ../../nixos/pve.nix

    ../../nixos/optional-apps/ncps-client.nix

    ./enable-smart.nix
    ./hardware-configuration.nix
    ./openvswitch.nix
  ];

  boot.kernelParams = [
    "amd_pstate=active"
    "amd_pstate.shared_mem=1"

    "amd_iommu=on"
    "iommu=pt"
    "vfio-pci.ids=1002:164c,1002:1637"
  ];

  boot.kernelModules = [ "dm_thin_pool" ];
  boot.blacklistedKernelModules = [ "amd_sfh" ];
  boot.extraModprobeConfig = ''
    options vfio-pci ids=1002:164c,1002:1637
    softdep amdgpu pre: vfio-pci
    softdep snd_hda_intel pre: vfio-pci
  '';

  boot.loader.grub = {
    efiSupport = true;
    device = "nodev";
  };

  lantian.backup = {
    enable = true;
    resticRepos = [ "home" ];
  };

  nix.settings = {
    max-jobs = lib.mkForce 1;
    cores = lib.mkForce 4;
    extra-system-features = [ "aarch64-cross" ];
  };

  lantian.backup.paths = lib.mkForce {
    nvme-nixos-home-vm = {
      snapshotFrom = "/nix/persistent/var/lib/vz/virtiofs";
      snapshotTo = "/nix/persistent/var/lib/vz/virtiofs/.snapshot-nixos-home-vm";
      backupPath = "/nix/persistent/var/lib/vz/virtiofs/.snapshot-nixos-home-vm/virtiofs/nixos-home-vm/persistent";
    };
  };

  services.proxmox-ve.bridges = [ "br0" ];
  services.proxmox-ve.ipAddress = LT.this.interconnect.IPv4;

  networking.hosts = {
    "${LT.this.interconnect.IPv4}" = [ config.networking.hostName ];
    "${LT.hosts.ml-builder.interconnect.IPv4}" = [ "ml-builder.zhyi.xin" ];
  };
  networking.nameservers = lib.mkForce [
    "198.19.0.253"
    "223.5.5.5"
  ];

  hardware.graphics.enable = true;
  hardware.graphics.extraPackages = [ pkgs.mesa.drivers ];

  systemd.network.networks.br0 = {
    address = [ "${LT.this.interconnect.IPv4}/24" ];
    gateway = [ "192.168.0.1" ];
    matchConfig.Name = "br0";
    linkConfig.MTUBytes = "9000";
    networkConfig.IPv6AcceptRA = "yes";
  };

  systemd.services.pve-proxy-cert-install = {
    description = "Install synced Let's Encrypt cert into pveproxy";
    after = [ "rsync-nix-sync-servers.service" ];
    wants = [ "rsync-nix-sync-servers.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "pve-proxy-cert-install" ''
        set -euo pipefail
        certDir=/nix/sync-servers/acme/lets-encrypt-pve-5700u.zhyi.xin-ecc
        if [ ! -f "$certDir/fullchain.pem" ] || [ ! -f "$certDir/key.pem" ]; then
          exit 0
        fi
        # /etc/pve is pmxcfs (FUSE): chmod is not allowed there, so install
        # the certificate through the PVE CLI which writes pveproxy-ssl with
        # the correct modes.
        ${pkgs.pve-manager}/bin/pvenode cert set "$certDir/fullchain.pem" "$certDir/key.pem" --force
        ${pkgs.systemd}/bin/systemctl try-restart pveproxy.service
      '';
    };
  };

  systemd.paths.pve-proxy-cert-install = {
    wantedBy = [ "multi-user.target" ];
    pathConfig = {
      Unit = "pve-proxy-cert-install.service";
      PathChanged = "/nix/sync-servers/acme/lets-encrypt-pve-5700u.zhyi.xin-ecc";
    };
  };

  systemd.services.pve-vfio-power = {
    description = "Keep passthrough PCI functions out of runtime D3";
    before = [ "pve-guests.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "pve-vfio-power" ''
        for d in 0000:04:00.0 0000:04:00.1 0000:04:00.3 0000:04:00.4; do
          [ -e "/sys/bus/pci/devices/$d/power/control" ] || continue
          echo on > "/sys/bus/pci/devices/$d/power/control"
        done
      '';
    };
  };
}
