{ lib, pkgs, ... }:
let
  apps = [
    "moe.launcher.an-anime-game-launcher"
    "moe.launcher.sleepy-launcher"
    "moe.launcher.the-honkers-railway-launcher"
  ];
  flatpak = "${pkgs.flatpak}/bin/flatpak";
  install = pkgs.writeShellScript "flatpak-mihoyo-games" ''
    set -eu
    missing=0
    for app in ${lib.escapeShellArgs apps}; do
      ${flatpak} info --user "$app" > /dev/null 2>&1 || missing=1
    done
    if [ "$missing" -eq 0 ]; then
      exit 0
    fi
    ${flatpak} remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    for app in ${lib.escapeShellArgs apps}; do
      if ! ${flatpak} info --user "$app" > /dev/null 2>&1; then
        ${flatpak} install --user --noninteractive --assumeyes flathub "$app"
      fi
    done
  '';
in
{
  systemd.user.services.flatpak-mihoyo-games = {
    Unit.Description = "Install the miHoYo game launchers from Flathub";
    Service = {
      Type = "oneshot";
      ExecStart = install;
      TimeoutStartSec = "60min";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
