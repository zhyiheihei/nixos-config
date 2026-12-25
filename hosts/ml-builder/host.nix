{
  tags,
  geo,
  constants,
  ...
}:
{
  index = 114;
  x86ArchLevel = 3;
  tags = with tags; [
    client
    nix-builder
  ];

  cpuThreads = 28;
  nixBuilder.maxJobs = 2;

  vramGB = 24;

  hostname = "ml-builder.zhyi.xin";

  city = geo.cities."CN Ningbo";

  ssh.ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEL+VnRYwULTdXkJtOCqoKY4COzWxHNz9glsndnSbZxl";

  zerotier = "2c86750714";
  firewalled = true;
  manualDeploy = true;
  interconnect = {
    name = "home-lan";
    IPv4 = "192.168.0.50";
  };

  dn42.region = constants.dn42.region.Asia-E;

}
