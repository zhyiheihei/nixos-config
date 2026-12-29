_: final: prev: {
  firefox-runtime-patch =
    firefox:
    if prev.stdenv.hostPlatform.system == "x86_64-linux" then
      (final.callPackage ../pkgs/firefox-runtime-patch { }) firefox
    else
      firefox;
}
