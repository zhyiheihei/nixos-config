{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  wrapGAppsHook3,
  gtk3,
  gdk-pixbuf,
  cairo,
  glib,
  dbus,
  libsoup_3,
  webkitgtk_4_1,
  libayatana-appindicator,
  openssl,
}:
stdenv.mkDerivation rec {
  pname = "clash-verge-rev";
  version = "2.5.2";

  src = fetchurl {
    url = "https://github.com/clash-verge-rev/clash-verge-rev/releases/download/v${version}/Clash.Verge_${version}_amd64.deb";
    hash = "sha256-A1yD7RSxbfHdOX5dcQs0vt1dJ762Z4VJzq7q35vBZ+0=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    wrapGAppsHook3
  ];

  buildInputs = [
    gtk3
    gdk-pixbuf
    cairo
    glib
    dbus
    libsoup_3
    webkitgtk_4_1
    libayatana-appindicator
    openssl
    stdenv.cc.cc.lib
  ];

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    dpkg-deb -x "$src" deb
    mkdir -p "$out/bin" "$out/lib" "$out/share"
    cp -r deb/usr/bin/. "$out/bin/"
    cp -r "deb/usr/lib/Clash Verge" "$out/lib/"
    cp -r deb/usr/share/. "$out/share/"
    mv "$out/share/applications/Clash Verge.desktop" \
      "$out/share/applications/clash-verge.desktop"
    runHook postInstall
  '';

  preFixup = ''
    gappsWrapperArgs+=(--prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ libayatana-appindicator ]})
  '';

  meta = {
    description = "Clash GUI based on tauri";
    homepage = "https://github.com/clash-verge-rev/clash-verge-rev";
    license = lib.licenses.gpl3Only;
    mainProgram = "clash-verge";
    platforms = [ "x86_64-linux" ];
  };
}
