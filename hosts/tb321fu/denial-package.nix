# Vendored from tb321fu-nixos pkgs/denial (upstream pins 0.7.6, whose Arch
# packages are no longer served); only the version and the two src hashes differ.
# Denial only publishes Arch Linux ARM builds, so the binaries are repacked here
# together with the NixOS session, polkit and systemd integration.
{ pkgs }:

let
  inherit (pkgs) lib;

  runtimeLibraryPath = lib.makeLibraryPath (
    with pkgs;
    [
      libglvnd
      mesa
      pam
      libpulseaudio
      ddcutil
      vulkan-loader
      wayland
      pipewire
      libgbm
    ]
  );
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "denial";
  version = "0.7.12";
  dontUnpack = true;
  dontStrip = true;
  srcs = [
    (pkgs.fetchurl {
      url = "https://github.com/denialwm/denial/releases/download/v0.7.12/denial-0.7.12-1-aarch64.pkg.tar.zst";
      hash = "sha256-A9iQLD2Q+oOSWNo1prCTvTsURc8s9njpTDcclZkZx8E=";
    })
    (pkgs.fetchurl {
      url = "https://github.com/denialwm/denial/releases/download/v0.7.12/denial-flutter-engine-1.0.7.12-1-aarch64.pkg.tar.zst";
      hash = "sha256-46zU9vyE+Nr9mPKKz0NN7NEMKSir6poawtTrOUiWV6s=";
    })
  ];

  # The upstream aarch64 packages are built from the Denial source with the
  # pinned Flutter engine. They are repackaged here because Denial's Nix flake
  # still has an x86_64-only output set.
  nativeBuildInputs = with pkgs; [
    libarchive
    autoPatchelfHook
    makeWrapper
    patchelf
  ];

  buildInputs = with pkgs; [
    fontconfig
    glib
    libgbm
    libgcc
    libinput
    libxkbcommon
    mesa
    polkit
    seatd
    systemd
    vulkan-loader
    wayland
  ];

  installPhase = ''
    runHook preInstall

    mkdir -p unpack $out
    for src in $srcs; do
      ${pkgs.libarchive}/bin/bsdtar -xf "$src" -C unpack
    done
    cp -a unpack/usr/. $out/
    mkdir -p $out/etc
    cp -a unpack/etc/. $out/etc/
    chmod -R u+w $out

    # denial-portal has the polkit dialog path compiled in as /usr/... .
    # Keep the original binary under libexec and pass the store path.
    mkdir -p $out/libexec/denial
    mv $out/bin/denial-portal $out/libexec/denial/denial-portal
    makeWrapper $out/libexec/denial/denial-portal $out/bin/denial-portal \
      --add-flags "--dialog $out/lib/denial-apps/polkit"

    # Desktop files and application entries.
    sed -i "s|/usr/bin/denial-session|$out/bin/denial-session|g" \
      $out/share/wayland-sessions/denial.desktop
    # The display manager has already authenticated the user; do not force
    # Denial's startup lock.
    sed -i 's/ --start-locked//' $out/share/wayland-sessions/denial.desktop
    sed -i "s|/usr/lib/denial-apps/settings|$out/lib/denial-apps/settings|g" \
      $out/share/applications/*.desktop

    # systemd user units and D-Bus service files.
    sed -i "s|/usr/bin/denial-|$out/bin/denial-|g" \
      $out/lib/systemd/user/*.service \
      $out/share/dbus-1/services/*.service

    substituteInPlace $out/lib/systemd/system/denial-protect@.service \
      --replace-fail '/bin/sh /usr/lib/denial' "$out/lib/denial"

    substituteInPlace $out/lib/systemd/system-sleep/denial-suspend-mode \
      --replace-fail '#!/bin/sh' "#!${pkgs.bash}/bin/bash" \
      --replace-fail "sed 's/\\[//g; s/\\]//g'" "${pkgs.gnused}/bin/sed 's/\\[//g; s/\\]//g'" \
      --replace-fail 'command -v loginctl' "test -x ${pkgs.systemd}/bin/loginctl" \
      --replace-fail 'loginctl list-sessions' "${pkgs.systemd}/bin/loginctl list-sessions" \
      --replace-fail 'loginctl show-session' "${pkgs.systemd}/bin/loginctl show-session" \
      --replace-fail 'loginctl show-user' "${pkgs.systemd}/bin/loginctl show-user" \
      --replace-fail 'logger -t denial-suspend-mode' "${pkgs.util-linux}/bin/logger -t denial-suspend-mode"

    substituteInPlace $out/lib/denial/denial-protect-session \
      --replace-fail '#!/bin/sh' "#!${pkgs.bash}/bin/bash" \
      --replace-fail 'systemctl set-property' "${pkgs.systemd}/bin/systemctl set-property" \
      --replace-fail 'chown root' "${pkgs.coreutils}/bin/chown root"

    patchShebangs $out/bin $out/lib

    wrapProgram $out/bin/denial-session \
      --prefix PATH : ${
        lib.makeBinPath (
          with pkgs;
          [
            coreutils
            systemd
            xwayland
          ]
        )
      }

    runHook postInstall
  '';

  # deniald, the Flutter engine and the GPUI apps load EGL/GLES/Vulkan/PAM/
  # PulseAudio libraries with dlopen, so those libraries are not in DT_NEEDED.
  # Give them an explicit RUNPATH in addition to autoPatchelf's NEEDED paths.
  postFixup = ''
    for f in \
      $out/bin/deniald \
      $out/bin/denialctl \
      $out/libexec/denial/denial-portal \
      $out/lib/denial/flutter/lib/libflutter_engine.so \
      $out/lib/denial-apps/settings \
      $out/lib/denial-apps/polkit
    do
      if [ -f "$f" ]; then
        patchelf --add-rpath '${runtimeLibraryPath}' "$f"
      fi
    done
  '';

  # autoPatchelfHook's Python environment needs its site-packages explicitly
  # on the path when building under the qemu-user binfmt setup.
  preFixup = ''
    export PYTHONPATH="${
      pkgs.python3.withPackages (ps: [ ps.pyelftools ])
    }/lib/python${pkgs.lib.versions.majorMinor pkgs.python3.version}/site-packages"
  '';

  # autoPatchelfHook overwrites a postFixup RPATH; ask it to append the
  # dlopen-only libraries (EGL/Vulkan/Wayland/PipeWire/Pulse) instead.
  appendRunpaths = runtimeLibraryPath;

  passthru.providedSessions = [ "denial" ];

  meta = {
    description = "Denial, a Flutter-native Wayland compositor";
    homepage = "https://github.com/denialwm/denial";
    license = lib.licenses.gpl3Plus;
    platforms = [ "aarch64-linux" ];
    mainProgram = "deniald";
  };
}
