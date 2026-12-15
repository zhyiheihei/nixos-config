# ZTE F50 / MU300 (Unisoc UMS9620), a 5G pocket router.
#
# The board support lives in its own repository (the `f50-mu300` input): the
# kernel, /opt/mu300, the units and the rootfs builder. Its fleet adapter
# (nixosModules.fleet) turns that into the fleet's layout - tmpfs root, btrfs /nix
# mounted by the board's initramfs - and satisfies the hardening assertions the
# fleet policy makes per service.
{
  inputs,
  lib,
  pkgs,
  LT,
  ...
}:

{
  # In the WG mesh like every other server. The peer's own endpoint stays null
  # (carrier NAT, no public address), so this node dials out to the others; the
  # private key comes from sops (per-host/wg-priv/f50.yaml), the public key is in
  # the secrets repository's wg-pubkey.nix.
  lantian.wg-mesh.enable = true;
  # The radio is on: this is the box the phone connects to. The AP bring-up has
  # to survive the SC2355's power-up, which the board module handles by settling
  # the country before hostapd touches the radio (mu300-hotspot's ExecStartPre);
  # if the chip drops the regdomain write the unit fails instead of re-initing
  # the firmware, and the AP retries later.
  lantian.mu300.router.wifi = lib.mkForce true;
  # ZeroTier picks its transport interfaces from the fleet's known WAN/LAN name
  # prefixes; this board's uplink is the modem's sipa_eth*, which matches none of
  # them, so the daemon bound only to br-lan and stayed OFFLINE forever. The
  # router host adds "ppp" for its PPPoE uplink the same way.
  services.zerotierone.localConf.settings.interfacePrefixBlacklist = lib.mkForce (
    pkgs.callPackage ../../nixos/minimal-components/zerotier/whitelist_to_blacklist.nix { } (
      (builtins.filter (v: v != "ns") (
        LT.constants.interfacePrefixes.WAN ++ LT.constants.interfacePrefixes.LAN
      ))
      ++ [ "sipa_eth" ]
    )
  );

  # colmena deploys by pushing the closure over ssh-ng://, which is the store
  # daemon on the target; the board's own configuration turns it off because a
  # device never builds anything by itself. Without it every deploy ends in
  # "cannot connect to socket at /nix/var/nix/daemon-socket/socket".
  systemd.services.nix-daemon.enable = lib.mkForce true;
  systemd.sockets.nix-daemon.enable = lib.mkForce true;

  # colmena builds on the target whenever the deploying machine's system differs,
  # and this is a phone SoC: an aarch64 closure compiled on it takes ten minutes
  # where the fleet's aarch64 builder needs one. Build here (the configured remote
  # builders cover aarch64) and copy the result over the USB link.
  deployment.buildOnTarget = false;

  lantian.disable-watchdog.enable = false;
  systemd.settings.Manager.RuntimeWatchdogSec = lib.mkForce "45s";
  # No vhosts on a pocket router, and no netns instances either: the DNS roles the
  # fleet gives its servers (authoritative knot, recursor in its own namespace)
  # belong to hosts with a stable address and a zone to serve. Their units are
  # still defined by the server profile, so switch them off explicitly - an
  # installed unit that cannot start fails every activation.
  services.nginx.enable = lib.mkForce false;
  environment.etc."nginx/nginx.conf".enable = lib.mkForce false;
  lantian.netns.coredns-authoritative.enable = lib.mkForce false;
  lantian.netns.powerdns-recursor.enable = lib.mkForce false;
  services.pdns-recursor.enable = lib.mkForce false;

  # podman, for the containers this server runs. Only images built natively can
  # have it: crun links criu, whose cross build does not work.
  lantian.mu300.containers = true;

  # knot and its exporter go with the coredns instance: this host serves no
  # zones, and both units are defined by the server profile regardless.
  services.knot.enable = lib.mkForce false;
  services.prometheus.exporters.knot.enable = lib.mkForce false;
  # The exporter's unit is defined by the coredns module whether or not the
  # exporter is on; the fleet's restart policy only looks at enabled units.
  systemd.services."prometheus-knot-exporter".enable = lib.mkForce false;

  # The fleet WAN patterns omit the modem and its LAN policy rejects DHCP and
  # forwarding to sipa_eth0. DNS redirection to fleet DNS is not for this router.
  lantian.firewall.zones = {
    MU300_LAN = {
      priority = 10;
      interfaces = [ "br-lan" ];
      interfaceWildcard = false;
      inputPolicy = "accept";
      forwardTo = [ "MU300_CELLULAR" ];
      # What the router itself serves on that LAN; port-audit compares every
      # wildcard listener against the zones' local ports, and the cellular zone
      # keeps them off the uplink. dnsmasq answers DNS and DHCP, the resolver
      # also takes mDNS and LLMNR, cockpit listens on 9090.
      udpPorts = {
        "53".type = "local";
        "67".type = "local";
        "5353".type = "local";
        "5355".type = "local";
      };
      tcpPorts = {
        "53".type = "local";
        "5355".type = "local";
        "9090".type = "local";
      };
    };
    MU300_CELLULAR = {
      interfaces = [ "sipa_eth" ];
    };
  };
  lantian.firewall.presets.dns-redirect.enable = lib.mkForce false;

  # sops works: sops.age.sshKeyPaths points at /nix/persistent/etc/ssh, which is
  # the host key mu300-identity keeps across deploys, and its age recipient
  # (age1k0z8zyt…) is in the secrets repository's .sops.yaml.

  imports = [
    ../../nixos/server.nix

    inputs.f50-mu300.nixosModules.default
    inputs.f50-mu300.nixosModules.fleet
    "${inputs.f50-mu300}/hosts/f50/configuration.nix"
  ];
}
