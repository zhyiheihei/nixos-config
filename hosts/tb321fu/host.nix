{
  tags,
  geo,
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
  ssh.ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGPVhxMboV1W1YBhPZjjLkSFMcOEFneIqmp2TSke+znJ tb321fu";
}
