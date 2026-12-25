{
  pkgs,
  lib,
  LT,
  osConfig,
  config,
  inputs,
  ...
}:
let
  calibre-override-desktop = lib.hiPrio (
    pkgs.runCommand "calibre-override-desktop" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
      mkdir -p $out/bin
      for F in ${pkgs.calibre}/bin/*; do
        [ -f "$F" ] || continue
        makeWrapper "$F" $out/bin/$(basename "$F") ${LT.constants.forceX11WrapperArgs}
      done

      mkdir -p $out/share/applications
      for F in ${pkgs.calibre}/share/applications/*; do
        sed "/MimeType=/d" < "$F" > $out/share/applications/$(basename "$F")
      done
    ''
  );
  x86 = pkgs.stdenv.hostPlatform.isx86_64;
  available = pkg: x86 || (builtins.tryEval pkg.drvPath).success;
in
{
  imports = [ inputs.nix-index-database.homeModules.nix-index ];

  home.packages = lib.filter available (
    with pkgs;
    lib.flatten (
      [
        # keep-sorted start
        (hashcat.override { cudaSupport = true; })
        # error: collision between `/nix/store/2vkk2dnf693fzhlx7v2wn2kcvflgkih9-qqmusic-1.1.5/opt/LICENSE.electron.txt' and `/nix/store/zwgihw847calnxy6ff341l1qkilmn8hm-qq-3.2.2-18394/opt/LICENSE.electron.txt'
        (lib.hiPrio nur-xddxdd.qq)
        (lib.optional x86 crychic)
        (lib.optional x86 inputs.zhyi-packages.packages.${pkgs.stdenv.hostPlatform.system}.lceda-pro-bin)
        (lib.optional x86 inputs.zhyi-packages.packages.${pkgs.stdenv.hostPlatform.system}.nexttodo)
        (lib.optional x86 picoforge)
        (lib.optional x86 sable-next)
        (nur-xddxdd.folia-major-bin.override { renderNode = null; }) # RenderNode override only needed on KDE
        _86box-with-roms
        apache-directory-studio
        attic-client
        audacious
        brotli
        bzip2
        colmena
        exiftool
        ffmpeg-full
        file-roller
        filezilla
        gcdemu
        gedit
        gimp
        gopher
        handbrake
        imagemagick
        immich-cli
        jpegoptim
        kicad
        lbzip2
        libfaketime
        linphone
        llm-agents.agentsview
        loupe
        lx-music-desktop
        macchanger
        markdown-apa7th-docx
        mediainfo
        megatools
        microcom
        microfetch
        moonlight-qt
        ncdu
        nur-xddxdd.baidupcs-go
        nur-xddxdd.browseros
        nur-xddxdd.cardpointers-cli
        nur-xddxdd.flashbrowser
        nur-xddxdd.google-earth-pro
        nur-xddxdd.gopherus
        nur-xddxdd.kuake-cli
        nur-xddxdd.lantianCustomized.materialgram
        nur-xddxdd.mages-bin
        nur-xddxdd.ncmdump-rs
        nur-xddxdd.qqmusic
        nur-xddxdd.runpodctl
        nur-xddxdd.space-cadet-pinball-full-tilt
        nur-xddxdd.wechat-uos-sandboxed
        nur-xddxdd.witch-weapon
        nvfetcher
        optipng
        p7zip
        parallel
        parsec-bin
        payload-dumper-go
        piliplus
        powertop
        pwgen
        qbittorrent-enhanced
        qrcp
        rar
        siyuan
        steam-run
        synadm
        tigervnc
        tor-browser
        unar
        ventoy-full
        virt-manager
        vlc
        winetricks
        wpsoffice
        xca
        xdg-ninja
        yubioath-flutter
        z-library-desktop
        zoom-us
        # keep-sorted end
      ]
      ++ lib.optionals (osConfig.networking.hostName == "ml-laptop") [
        nur-xddxdd.bambu-studio-bin
        nur-xddxdd.svp_4_6
      ]
    )
  );

  programs.nix-index = {
    enable = true;
    symlinkToCacheHome = true;
    enableBashIntegration = false;
    enableZshIntegration = false;
  };
  programs.nix-index-database.comma.enable = true;

  programs.aria2.enable = true;

  programs.calibre = {
    enable = true;
    package = calibre-override-desktop;
  };

  programs.dbeaver = {
    enable = true;
    package = pkgs.dbeaver-bin;
  };

  programs.distrobox.enable = true;

  programs.prismlauncher.enable = true;

  programs.zapzap.enable = true;

  services.remmina = {
    enable = true;
    addRdpMimeTypeAssoc = true;
    systemdService.enable = false;
  };

  # Tidy home directory
  nix.enable = lib.mkForce false; # nix will be provided by system config
  home.sessionVariables = {
    # keep-sorted start
    CUDA_CACHE_PATH = "${config.xdg.cacheHome}/nv";
    WINEPREFIX = "${config.xdg.dataHome}/wine";
    # keep-sorted end
  };
}
