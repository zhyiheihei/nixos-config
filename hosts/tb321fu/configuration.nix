{
  config,
  lib,
  LT,
  inputs,
  self,
  pkgs,
  tbKernel,
  ...
}:
{
  disabledModules = [
    "${self.outPath}/nixos/client-components/cups.nix"
    ../../nixos/client-apps/thunderbird.nix
    ../../nixos/client-apps/steam.nix
    ../../nixos/client-components/tlp.nix
    ../../nixos/client-apps/fcitx
  ];

  home-manager.sharedModules = [
    {
      disabledModules = [
        ../../home/client-apps/thunderbird
        ../../home/client-apps/wine.nix
        ../../home/client-apps/force-x11.nix
        ../../home/client-apps/discord.nix
        ../../home/client-apps/packages.nix
        ../../home/client-apps/dev-tools.nix
      ];
    }
    ./home-client.nix
  ];

  imports = [
    ../../nixos/client.nix
    ../../nixos/optional-apps/sunshine.nix
    ./fcitx.nix
    ./hardware-configuration.nix
  ];

  sops.secrets.pi-workbuddy-api-key = {
    sopsFile = LT.secret "llm-providers/workbuddy-api-key.yaml";
    key = "workbuddy-api-key";
    owner = "zhyi";
    group = "users";
    mode = "0400";
  };

  # The fork's patched firefox/librewolf are never cached, so aarch64 would
  # compile them for hours. The plain nixpkgs builds come straight from ncps.
  programs.firefox.package = lib.mkForce pkgs.firefox;

  hardware.intel-gpu-tools.enable = lib.mkForce false;
  hardware.graphics.enable32Bit = lib.mkForce false;
  hardware.graphics.extraPackages = lib.mkForce [ ];

  lantian.backup = {
    enable = true;
    resticRepos = [ "home" ];
  };

  # The client profile sets iwd as the NetworkManager Wi-Fi backend. On this
  # tablet NetworkManager never takes the station over that way -- its journal
  # only shows `device (/net/connman/iwd/0): not in expected unavailable
  # state!` and wlan0 stays unassociated. Upstream tb321fu-nixos leaves the
  # backend at the upstream default, so keep the fleet client profile otherwise
  # untouched and use the default backend here.
  hardware.wirelessRegulatoryDatabase = true;
  sops.secrets.wpa-secrets = {
    sopsFile = LT.secret "per-host/wifi/tb321fu.yaml";
    mode = "0400";
  };
  networking.networkmanager = {
    wifi.backend = lib.mkForce "wpa_supplicant";
    ensureProfiles = {
      environmentFiles = [ config.sops.secrets.wpa-secrets.path ];
      profiles."moli-1004-backup" = {
        connection = {
          id = "moli-1004-backup";
          type = "wifi";
          permissions = "";
        };
        wifi = {
          mode = "infrastructure";
          ssid = "moli-1004-backup";
        };
        wifi-security = {
          auth-alg = "open";
          key-mgmt = "wpa-psk";
          psk = "$psk_tb321fu";
        };
        ipv4 = {
          method = "manual";
          address1 = "${LT.this.interconnect.IPv4}/24,192.168.0.1";
          dns = "192.168.0.1;";
        };
        ipv6 = {
          addr-gen-mode = "eui64";
          method = "auto";
        };
      };
    };
  };
  systemd.services.NetworkManager-ensure-profiles = {
    requires = [ "sops-install-secrets.service" ];
    after = [ "sops-install-secrets.service" ];
  };
  # NetworkManager starts this supplicant itself (dbusControlled), so it has to
  # satisfy the service policies that iwd never triggered on this host.
  lantian.harden."wpa_supplicant" = {
    enable = "network";
    enableConfinement = false;
  };
  systemd.services.wpa_supplicant.serviceConfig = {
    Restart = "always";
    RestartSec = 3;
    ProcSubset = lib.mkForce "all";
    ProtectProc = lib.mkForce "default";
  };

  # Sunshine streams the tablet's own panel to a Moonlight client. This SoC has
  # no CUDA/VAAPI encoder and umbriel only exposes wlr screencopy, so use the
  # software encoder and skip the kwin-specific resolution prep command.
  services.sunshine = {
    package = lib.mkForce pkgs.sunshine;
    settings = {
      capture = lib.mkForce "wlr";
      encoder = lib.mkForce "software";
      output_name = lib.mkForce "DSI-1";
      global_prep_cmd = lib.mkForce "[]";
      upnp = lib.mkForce "false";
      csrf_allowed_origins = lib.mkForce "https://192.168.0.69:47990,https://198.18.0.135:47990,https://tb321fu.zhyi.xin:47990";
    };
  };

  # Sunshine stores the web credentials and every paired client certificate in
  # $XDG_CONFIG_HOME/sunshine. /home is a tmpfs here, so keep that state on the
  # persistent subvolume instead; otherwise each reboot needs a fresh pairing.
  systemd.user.services.sunshine.environment.XDG_CONFIG_HOME = "/nix/persistent/sunshine-config";

  lantian.kernel = lib.mkForce tbKernel;
  boot.kernelPackages = lib.mkForce (pkgs.linuxPackagesFor tbKernel);
  boot.extraModulePackages = lib.mkForce [ ];
  boot.kernelModules = lib.mkForce [
    "ath12k"
    "ath12k_wifi7"
    "rfkill"
  ];

  fileSystems."/run/nullfs".enable = lib.mkForce false;
  fileSystems."/persistent".enable = false;
  fileSystems."/persist-home".enable = false;
  fileSystems."/home".enable = false;

  fileSystems."/" = lib.mkOverride 40 {
    device = "tmpfs";
    fsType = "tmpfs";
    options = [
      "relatime"
      "mode=755"
      "nosuid"
      "nodev"
      "size=80%"
    ];
  };

  fileSystems."/boot" = lib.mkOverride 40 {
    device = "/dev/disk/by-partlabel/super";
    fsType = "vfat";
    neededForBoot = true;
    options = [
      "fmask=0077"
      "dmask=0077"
      "nosuid"
      "nodev"
      "noexec"
    ];
  };

  fileSystems."/nix" = lib.mkForce {
    device = "/dev/disk/by-partlabel/userdata";
    fsType = "btrfs";
    neededForBoot = true;
    options = [
      "subvol=nix"
      "compress-force=zstd"
      "autodefrag"
      "nosuid"
      "nodev"
    ];
  };

  fileSystems."/nix/persistent" = {
    device = "/dev/disk/by-partlabel/userdata";
    fsType = "btrfs";
    neededForBoot = true;
    options = [
      "subvol=persistent"
      "compress-force=zstd"
      "autodefrag"
      "nosuid"
      "nodev"
    ];
  };

  fileSystems."/nix/persistent/home" = {
    device = "/dev/disk/by-partlabel/userdata";
    fsType = "btrfs";
    options = [
      "subvol=home-persist"
      "compress-force=zstd"
      "autodefrag"
      "nosuid"
      "nodev"
    ];
  };

  nix.settings.substituters = lib.mkOverride 40 [
    "file://${inputs.tb321fu-nixos}/prebuilt/kernel"
    "http://192.168.0.56:${LT.portStr.Ncps}"
  ];

  systemd.tmpfiles.rules = [
    "c /dev/rfkill 0600 root root 10 242 - -"
    "d /nix/persistent/sunshine-config 0700 zhyi users -"
  ];

  services.upower.enable = true;
}
