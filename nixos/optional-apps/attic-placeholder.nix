_: {
  lantian.nginxVhosts = {
    "attic.zhyi.xin" = {
      locations = {
        "/".return =
          "400 'Binary cache migrated: https://github.com/xddxdd/nix-cachyos-kernel/issues/110#issuecomment-6386974695'";
      };

      sslCertificate = "lets-encrypt-zhyi.xin";
      noIndex.enable = true;
    };
  };
}
