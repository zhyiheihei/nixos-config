{
  tags,
  geo,
  ...
}:
{
  index = 127;
  system = "aarch64-linux";
  tags = with tags; [
    low-ram
  ];
  cpuThreads = 4;
  city = geo.cities."CN Ningbo";
  zerotier = "0bfc768f99";

  manualDeploy = true;
}
