{
  tags,
  geo,
  constants,
  ...
}:
{
  index = 133;
  x86ArchLevel = 4;
  tags = with tags; [
    public-facing
    server
  ];
  cpuThreads = 4;
  hostname = "tencent-zcc.zhyi.xin";
  city = geo.cities."CN Ningbo";

  ssh.ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBR5bmxawp50aaiAZC21sIEPKu8cYJuGaQ457P6zrUPe root@tencent-zcc";

  public = {
    IPv4 = "122.51.242.40";
    IPv6 = "2402:4e00:c032:7b00:c00a:73f0:2ee6:0";
  };

  zerotier = "87c39871e2";

  dn42.region = constants.dn42.region.Asia-E;
}
