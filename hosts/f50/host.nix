{
  tags,
  geo,
  constants,
  ...
}:
{
  # A 5G pocket router that joins the fleet as a server. It has no public DNS
  # name and no fixed address off its own USB/Wi-Fi LAN, so it is deployed by
  # hand (manualDeploy) over that LAN; the key is the one the device itself
  # generated, kept across deploys by mu300-identity.
  index = 133;
  system = "aarch64-linux";

  tags = with tags; [
    server
  ];
  cpuThreads = 8;
  city = geo.cities."CN Ningbo";

  hostname = "192.168.77.1";
  sshPort = 2222;
  # the node's own ZeroTier identity (`cut -c1-10 /var/lib/zerotier-one/identity.public`
  # on the device); the controller assigns 198.18.0.<index> from it
  zerotier = "fa8ab3fb51";
  ssh.ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF8oZCtPHl94v6SdA8r7L6E6BenvtVUXUi7ZAq6uqvHj root@f50";

  dn42.region = constants.dn42.region.Asia-E;
  firewalled = true;
  manualDeploy = true;
}
