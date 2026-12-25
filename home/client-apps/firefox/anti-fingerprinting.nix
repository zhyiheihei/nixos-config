{
  pkgs,
  lib,
  osConfig,
  LT,
  ...
}:
let
  invisibleCore = pkgs.fetchFromGitHub {
    owner = "feder-cr";
    repo = "invisible_core";
    tag = "v74.88.0";
    hash = "sha256-r2lvkdCEVLrqq3c9egBXI7/GIzZWezTneHzhK2xTolo=";
  };

  locale = builtins.replaceStrings [ ".UTF-8" "_" ] [ "" "-" ] osConfig.i18n.defaultLocale;
  timezone = osConfig.time.timeZone;

  generatePrefs = pkgs.writeText "generate-stealth-prefs.py" ''
    import json
    import pathlib
    import sys
    import types

    root = pathlib.Path(sys.argv[1])
    pkg = types.ModuleType("invisible_core")
    pkg.__path__ = [str(root / "src" / "invisible_core")]
    sys.modules["invisible_core"] = pkg

    from invisible_core._fpforge import generate_profile
    from invisible_core.prefs import translate_profile_to_prefs

    profile = generate_profile(2547)
    prefs = translate_profile_to_prefs(
        profile,
        locale=${builtins.toJSON locale},
        timezone=${builtins.toJSON timezone},
    )

    features = prefs["zoom.stealth.gfx.feature_status"]
    if not any(entry.split("|", 1)[0] == "WEBRENDER_ANGLE_GL" for entry in features.split(",")):
        prefs["zoom.stealth.gfx.feature_status"] = features + ",WEBRENDER_ANGLE_GL|1"

    prefs.pop("zoom.stealth.branding.archive", None)
    prefs.pop("security.osclientcerts.autoload", None)

    with open(sys.argv[2], "w", encoding="utf-8") as f:
        json.dump(prefs, f)
  '';

  baselinePrefs =
    pkgs.runCommand "invisible-firefox-prefs-v74.88.0"
      {
        nativeBuildInputs = [ pkgs.python3 ];
      }
      ''
        python3 ${generatePrefs} ${invisibleCore} prefs.json
        mkdir -p $out
        mv prefs.json $out/prefs.json
      '';

  baseline = builtins.fromJSON (builtins.readFile "${baselinePrefs}/prefs.json");

  brandingArchive = pkgs.runCommand "invisible-core-branding.zip" { } ''
    cp ${invisibleCore}/src/invisible_core/branding/official/branding.zip $out
  '';

  panels = {
    "ml-laptop" = {
      width = 2880;
      height = 1800;
      refresh = 120;
    };
  };
  panel = panels.${osConfig.networking.hostName} or null;
  screenOverrides =
    if panel == null then
      { }
    else
      {
        "zoom.stealth.screen.width" = builtins.ceil (panel.width / osConfig.lantian.hidpi);
        "zoom.stealth.screen.height" = builtins.ceil (panel.height / osConfig.lantian.hidpi);
        "zoom.stealth.screen.device_width" = panel.width;
        "zoom.stealth.screen.device_height" = panel.height;
        "zoom.stealth.screen.avail_device_width" = panel.width;
        "zoom.stealth.screen.avail_device_height" = builtins.ceil (
          panel.height - baseline."zoom.stealth.screen.taskbar_px" * osConfig.lantian.hidpi
        );
        "layout.css.devPixelsPerPx" = builtins.toString osConfig.lantian.hidpi;
        "layout.frame_rate" = panel.refresh;
      };
in
{
  programs.firefox.profiles.zhyi.settings =
    baseline
    // screenOverrides
    // {
      "zoom.stealth.branding.archive" = "file://${brandingArchive}";
      "zoom.stealth.webrtc.host_ip" = "192.168.0.${builtins.toString LT.this.index}";
      "invisible_firefox.usage_ping.enabled" = false;
      "general.useragent.override" =
        let
          firefoxVersion = osConfig.programs.firefox.package.version;
        in
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:${lib.versions.majorMinor firefoxVersion}) Gecko/20100101 Firefox/${firefoxVersion}";
      "font.name.monospace.x-western" = lib.mkForce "Consolas";
      "font.name.sans-serif.x-western" = lib.mkForce "Arial";
      "font.name.serif.x-western" = lib.mkForce "Times New Roman";
    };
}
