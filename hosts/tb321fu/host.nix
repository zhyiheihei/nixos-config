{
  tags,
  geo,
  constants,
  ...
}:
{
  index = 135;
  system = "aarch64-linux";
  tags = with tags; [
    client
  ];
  cpuThreads = 8;
  city = geo.cities."CN Ningbo";
  manualDeploy = true;
  hostname = "192.168.0.69";
  ssh.ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGPVhxMboV1W1YBhPZjjLkSFMcOEFneIqmp2TSke+znJ tb321fu";
  zerotier = "f0bcd2ca38";
  firewalled = true;
  interconnect = {
    name = "home-lan";
    IPv4 = "192.168.0.69";
  };
  dn42.region = constants.dn42.region.Asia-E;
}
