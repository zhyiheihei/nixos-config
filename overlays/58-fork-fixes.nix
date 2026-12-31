_: final: prev: {
  aws-lc = prev.aws-lc.overrideAttrs (
    old:
    final.lib.optionalAttrs (prev.stdenv.buildPlatform != prev.stdenv.hostPlatform) {
      postPatch = (old.postPatch or "") + ''
        for f in CMakeLists.txt crypto/CMakeLists.txt; do
          sed -i 's|COMMAND ''${GO_EXECUTABLE} run|COMMAND env GOOS=linux GOARCH=${
            if prev.stdenv.hostPlatform.isAarch64 then "arm64" else "amd64"
          } ''${GO_EXECUTABLE} run|' "$f"
        done
      '';
    }
  );
  udisks = prev.udisks.overrideAttrs (
    old:
    final.lib.optionalAttrs prev.stdenv.hostPlatform.isAarch64 {
      doCheck = false;
    }
  );
  onnxruntime = prev.onnxruntime.overrideAttrs (_: {
    doCheck = false;
  });
  python314Packages = prev.python314Packages.overrideScope (
    _: pyPrev: {
      python-roborock = pyPrev.python-roborock.overridePythonAttrs (old: {
        pythonRelaxDeps = (old.pythonRelaxDeps or [ ]) ++ [ "pycryptodome" ];
      });
    }
  );
  python3Packages = prev.lib.dontRecurseIntoAttrs final.python314Packages;
  ncps = prev.ncps.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../patches/ncps-nonblocking-nar-prefetch.patch ];
  });
  sunshine-pairing-fixed = prev.sunshine.overrideAttrs (
    old:
    final.lib.optionalAttrs (old.version == "2026.914.233613") {
      patches = (old.patches or [ ]) ++ [
        (final.fetchpatch {
          name = "sunshine-replace-duplicate-client-certificates.patch";
          url = "https://github.com/LizardByte/Sunshine/commit/0daeb0e35bd320ccea758fca35342661a79d56b1.patch";
          hash = "sha256-HzHzVb59x4aGi8D810txtA9BvaTffDZA53CQvXd+V58=";
        })
        (final.fetchpatch {
          name = "sunshine-replace-abandoned-pairing-session.patch";
          url = "https://github.com/LizardByte/Sunshine/commit/c33f3b46faec2d24f03caf0de053af0fb7dd5dec.patch";
          hash = "sha256-RXFWpBXbUf2o2y3DdleKgq8SVQFPRp2I5t2kG8k5+UM=";
        })
      ];
    }
  );
  rustic = prev.rustic.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ final.pkg-config ];
    buildInputs = (old.buildInputs or [ ]) ++ [
      final.zstd
      final.aws-lc
    ];
  });
}
