{
  pkgs,
  lib,
  config,
  osConfig,
  LT,
  inputs,
  ...
}:
let
  unsupported = [
    "_86box-with-roms"
    "android-studio"
    "apache-directory-studio"
    "lens"
    "picoforge"
    "rar"
    "steam-run"
    "wpsoffice"
    "zoom-us"
  ];
  unsupportedNur = [
    "browseros"
    "flashbrowser"
    "google-earth-pro"
    "qqmusic"
    "witch-weapon"
  ];
  skip = pkgs.runCommandLocal "skip-unsupported" { } "mkdir -p $out";
  patchedPkgs =
    pkgs
    // lib.genAttrs unsupported (_: null)
    // {
      nur-xddxdd = pkgs.nur-xddxdd // lib.genAttrs unsupportedNur (_: null) // { qq = skip; };
    };
  patchedInputs = inputs // {
    zhyi-packages = inputs.zhyi-packages // {
      packages = inputs.zhyi-packages.packages // {
        aarch64-linux = inputs.zhyi-packages.packages.aarch64-linux // {
          lceda-pro-bin = null;
        };
      };
    };
  };
  patch =
    file:
    let
      module = import file {
        pkgs = patchedPkgs;
        inputs = patchedInputs;
        inherit
          lib
          config
          osConfig
          LT
          ;
      };
    in
    module
    // {
      home = (module.home or { }) // {
        packages = lib.filter (p: p != null && (p.name or "") != "skip-unsupported") (
          module.home.packages or [ ]
        );
      };
    };

  # Upstream's standalone layer-shell keyboard: tap-only devices need it to type
  # anywhere. Re-running the binary from inside the session does not reach the
  # running instance (it blocks instead of activating), so summoning it again
  # means restarting the unit, which maps a fresh surface.
  keypad = pkgs.callPackage "${inputs.tb321fu-nixos}/pkgs/tb321fu-keypad" { };
  keypadToggle = pkgs.writeShellScriptBin "tb321fu-keypad-toggle" ''
    exec ${pkgs.systemd}/bin/systemctl --user restart tb321fu-keypad.service
  '';
in
{
  imports = [
    (patch ../../home/client-apps/packages.nix)
    (patch ../../home/client-apps/dev-tools.nix)
  ];

  programs.librewolf.package = lib.mkForce pkgs.librewolf;

  home.packages = [
    keypad
    keypadToggle
  ];

  # Keep the keyboard docked at login; its Hide key hides it and the launcher
  # entry below brings it back without a hardware keyboard.
  systemd.user.services.tb321fu-keypad = {
    Unit = {
      Description = "TB321FU on-screen keyboard";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${keypad}/bin/tb321fu-keypad";
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  xdg.desktopEntries.tb321fu-keypad = {
    name = "屏幕键盘";
    comment = "Show the TB321FU on-screen keyboard again";
    exec = "tb321fu-keypad-toggle";
    icon = "input-keyboard";
    categories = [ "Utility" ];
    settings.StartupNotify = "false";
  };

  # 8" 1600x2560 panel mounted portrait: rotate it into landscape and run the
  # UI at 2x. The shared noctalia module only maps its own machines' outputs, so
  # this host pulls its output table in through umbriel's include mechanism
  # instead of touching the shared file or replacing the whole output table.
  # Touch is pinned to the panel, the power key opens the session menu and
  # Mod+Shift+K (hardware keyboards) re-shows the keypad.
  programs.umbriel.settings.include.files = [
    (pkgs.writeText "umbriel-dsi-1.toml" ''
      [output.DSI-1]
      enabled = true
      focus_at_startup = true
      scale = ${builtins.toString osConfig.lantian.hidpi}
      transform = "270"

      [input.touch]
      enabled = true
      map_to_output = "DSI-1"

      [keybinds.XF86PowerOff]
      action = "spawn noctalia msg panel-toggle session"
      allow_when_locked = false
      repeat = false

      [keybinds."Mod+Shift+K"]
      action = "spawn tb321fu-keypad-toggle"
      repeat = false
    '')
  ];
}
