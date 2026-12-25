{
  tags,
  geo,
  constants,
  ...
}:
{
  index = 129;
  system = "aarch64-linux";
  tags = with tags; [
    server
  ];
  cpuThreads = 8;
  city = geo.cities."CN Ningbo";
  ssh.ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFHX4OQA+OsOx2jxm8sqFI6a08kbC8duwP5ymzPykN5Z root@dragon-q8b";
  zerotier = "095fd45400";
  firewalled = true;
  interconnect = {
    name = "home-lan";
    IPv4 = "192.168.0.66";
  };

  dn42.region = constants.dn42.region.Asia-E;
}
