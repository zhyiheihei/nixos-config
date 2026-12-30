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
  rustic = prev.rustic.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ final.pkg-config ];
    buildInputs = (old.buildInputs or [ ]) ++ [
      final.zstd
      final.aws-lc
    ];
  });
}
