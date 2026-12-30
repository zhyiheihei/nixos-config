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
    "${inputs.tb321fu-nixos}/modules/system/tb321fu-primary-user.nix"
    "${inputs.tb321fu-nixos}/modules/apps/denial.nix"
    ./fcitx.nix
    ./hardware-configuration.nix
  ];

  # Denial is the phone shell upstream runs next to UMBRIEL: touch-first UI,
  # session menu, per-app windows. Upstream's Phonewave app packages (braun and
  # the denial-app-* set) 404 now, so the camera runs through PipeWire with
  # GNOME Snapshot instead and only the compositor itself is installed here.
  tb321fu.primaryUser.name = "zhyi";
  programs.denial = {
    enable = true;
    package = pkgs.callPackage ./denial-package.nix { };
  };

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

  # 8" 1600x2560 panel, same knob the laptops use. Feeds noctalia, firefox
  # devPixelsPerPx, the console font and mangohud; the umbriel output scale is
  # in hosts/tb321fu/home-client.nix because it needs the DSI-1 output table.
  lantian.hidpi = 2.0;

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

  # Upstream tb321fu-nixos carries two user-facing pieces this desktop needs:
  # a layer-shell on-screen keyboard (the tablet has no hardware keyboard) and
  # the camera stack, which the imported device module already wires into
  # PipeWire. Take the keyboard package from upstream rather than copying its
  # source here; the camera only needs a client, so use GNOME Snapshot, which
  # opens a PipeWire camera node.
  environment.systemPackages = [
    (pkgs.callPackage "${inputs.tb321fu-nixos}/pkgs/tb321fu-keypad" { })
    pkgs.snapshot
  ];

  lantian.kernel = lib.mkForce tbKernel;
  # Upstream's tb321fu-hardware.nix also assigns boot.kernelPackages, and the
  # fleet kernel component assigns it from lantian.kernel, so this one needs the
  # explicit priority to stay unique.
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

  # tb321fu-keypad injects key events through /dev/uinput; the sunshine module
  # already creates the device with group uinput, so only membership is missing.
  users.users.zhyi.extraGroups = [ "uinput" ];

  # systemd-logind defaults HandlePowerKey to poweroff, and the client profile
  # disables suspend, so one press of the tablet's power button shut the machine
  # down instead of blanking it. Upstream ignores the key at logind and handles it
  # in the compositor; do the same here so the key cannot power the tablet off.
  services.logind.settings.Login.HandlePowerKey = "ignore";

  # Login stack mirrors upstream: the graphical Noctalia Greeter replaces agreety.
  # It carries its own on-screen keyboard and lists the sessions from
  # /etc/greetd/environments (UMBRIEL and Denial), so logging out from the session
  # menu returns to a touch-usable screen instead of a text console on tty1.
  # Booting still autologins through greetd's initial session.
  services.displayManager.noctalia-greeter = {
    enable = true;
    passwordlessSyncUsers = [ "zhyi" ];
  };
  services.greetd.settings.default_session.command = lib.mkForce (
    lib.getExe' pkgs.noctalia-greeter "noctalia-greeter-session"
  );
  # Sessions the greeter offers after a logout: the desktop and the Denial phone
  # shell. Booting still autologins into whichever session the profile names.
  environment.etc."greetd/environments".text = lib.mkForce ''
    start-umbriel
    ${config.programs.denial.package}/bin/denial-session
  '';
  # Autologin wrapper: a previous compositor can outlive its greetd session (its
  # processes sit in user@1000.slice), and the fresh session then fails with
  # "Found 0 GPUs" because the old one still owns the DRM master. Ask it to quit
  # first, then start the desktop.
  services.greetd.settings.initial_session = lib.mkForce {
    command = toString (
      pkgs.writeShellScript "tb321fu-autologin" ''
        if ${pkgs.procps}/bin/pgrep -f 'bin/umbriel$' > /dev/null; then
          /etc/profiles/per-user/zhyi/bin/umbriel msg session-quit skip-confirmation > /dev/null 2>&1 || true
          ${pkgs.coreutils}/bin/sleep 1
          ${pkgs.procps}/bin/pkill -f 'bin/umbriel$' > /dev/null 2>&1 || true
          ${pkgs.coreutils}/bin/sleep 1
        fi
        exec /etc/profiles/per-user/zhyi/bin/start-umbriel
      ''
    );
    user = "zhyi";
  };
  # The greeter runs its own compositor on tty1, so the greeter account needs the
  # device groups (upstream sets the same three).
  users.users.greeter.extraGroups = [
    "video"
    "render"
    "input"
  ];
  # accounts-daemon comes with the greeter; the fleet profile asserts hardening
  # for every service, and this one predates that policy. Confinement is skipped
  # on purpose: its chroot would drag the whole font/tk closure onto the builder.
  lantian.harden."accounts-daemon" = {
    enable = "network";
    enableConfinement = false;
  };

  # DRM comes up late on this board: simpledrm claims card0 at 0.1s, then msm's
  # DSI phy probe defers and the real DRM device only appears at ~11s. greetd
  # autologins at ~2s, so umbriel finds only simpledrm, fails to take it and
  # exits with "Found 0 GPUs" -- the tablet then sits on the text greeter.
  # Hold greetd until a card with a DSI connector exists.
  systemd.services.greetd.serviceConfig.ExecStartPre = lib.mkBefore [
    (pkgs.writeShellScript "tb321fu-wait-drm" ''
      for _ in $(${pkgs.coreutils}/bin/seq 1 300); do
        if ${pkgs.coreutils}/bin/ls /sys/class/drm | ${pkgs.gnugrep}/bin/grep -q 'DSI-1'; then
          exit 0
        fi
        ${pkgs.coreutils}/bin/sleep 0.2
      done
      echo "no DSI DRM card after 60s" >&2
      exit 1
    '')
  ];
}
