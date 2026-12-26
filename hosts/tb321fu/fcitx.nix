{
  pkgs,
  ...
}:
let
  patchedPkgs = pkgs // {
    nur-xddxdd = pkgs.nur-xddxdd // {
      rime-custom-pinyin-dictionary = pkgs.runCommand "rime-custom-pinyin-dictionary-empty" { } ''
        mkdir -p $out/share/rime-data
        printf '%s\n' \
          '---' \
          'name: CustomPinyinDictionary' \
          'version: "1.0"' \
          'sort: by_weight' \
          'use_preset_vocabulary: false' \
          '...' \
          > $out/share/rime-data/CustomPinyinDictionary.dict.yaml
      '';
    };
  };
in
import ../../nixos/client-apps/fcitx/default.nix { pkgs = patchedPkgs; }
