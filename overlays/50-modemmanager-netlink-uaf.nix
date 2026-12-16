_: final: prev: {
  modemmanager = prev.modemmanager.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../patches/modemmanager-netlink-uaf.patch ];
  });
}
