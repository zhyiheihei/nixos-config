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
in
{
  imports = [
    (patch ../../home/client-apps/packages.nix)
    (patch ../../home/client-apps/dev-tools.nix)
  ];

  programs.librewolf.package = lib.mkForce pkgs.librewolf-bin;
}
