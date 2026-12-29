{
  tags,
  geo,
  constants,
  ...
}:
{
  # A 5G pocket router that joins the fleet as a server. It has no public DNS
  # name, so the deploy address is its ZeroTier address like every remote host;
  # it stays manualDeploy because the cellular link makes it the last host to
  # update. The key is the one the device itself generated, kept across deploys
  # by mu300-identity.
  index = 133;
  system = "aarch64-linux";

  tags = with tags; [
    server
    low-ram
  ];
  cpuThreads = 8;
  city = geo.cities."CN Ningbo";

  # the controller assigns this from the ZeroTier identity below
  hostname = "198.18.0.133";
  sshPort = 2222;
  # the node's own ZeroTier identity (`cut -c1-10 /var/lib/zerotier-one/identity.public`
  # on the device); the controller assigns 198.18.0.<index> from it
  zerotier = "fa8ab3fb51";
  ssh.ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF8oZCtPHl94v6SdA8r7L6E6BenvtVUXUi7ZAq6uqvHj root@f50";

  dn42.region = constants.dn42.region.Asia-E;
  manualDeploy = true;
}
