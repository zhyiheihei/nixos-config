{ tags, geo, ... }:
{
  index = 116;
  x86ArchLevel = 3;
  tags = with tags; [ nix-builder ];
  city = geo.cities."CN Ningbo";
  cpuThreads = 16;
  nixBuilder.maxJobs = 1;
  hostname = "pve-5700u.zhyi.xin";
  ssh.ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICo2gngU3agJnmKjwtp6qLF5YZH1EhmON8tKmdDyOGBd";
  zerotier = "706ba6d04d";
  firewalled = true;
  interconnect = {
    name = "home-lan";
    IPv4 = "192.168.0.2";
  };
}
