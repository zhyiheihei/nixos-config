{
  LT,
  lib,
  inputs,
  ...
}:
let

  reservations = import (inputs.secrets + "/dhcp-reservations.nix");
in
{

  users.users.kea = {
    isSystemUser = true;
    group = "kea";
  };
  users.groups.kea = { };

  # DHCPv6 (547) binds wildcard v6; LAN-only by policy
  lantian.firewall.zones = {
    LAN.udpPorts."${LT.portStr.DHCPv6.Server}".type = "local";
  };

  services.kea.dhcp4 = {
    enable = true;
    settings = {
      interfaces-config = {
        interfaces = [ "br-lan/192.168.0.1" ];
        dhcp-socket-type = "raw";
      };
      lease-database = {
        name = "/var/lib/kea/dhcp4.leases";
        persist = true;
        type = "memfile";
      };

      rebind-timer = 3600 * 6;
      renew-timer = 3600 * 3;
      valid-lifetime = 3600 * 12;

      # netboot.xyz ships one image per firmware architecture, selected by the
      # client architecture in option 93. Each class sets both the BOOTP file
      # field and option 67 because firmware differs in which one it reads; the
      # TFTP server address is per subnet through next-server. Architectures
      # without a netboot.xyz image (32-bit x86 UEFI, ARM32) get no boot file.
      client-classes = [
        {
          name = "pxe-bios";
          test = "option[93].hex == 0x0000";
          boot-file-name = "netboot.xyz.kpxe";
          option-data = [
            {
              name = "boot-file-name";
              data = "netboot.xyz.kpxe";
            }
          ];
        }
        {
          name = "pxe-uefi-x86";
          test = "option[93].hex == 0x0006 or option[93].hex == 0x0007 or option[93].hex == 0x0009";
          boot-file-name = "netboot.xyz.efi";
          option-data = [
            {
              name = "boot-file-name";
              data = "netboot.xyz.efi";
            }
          ];
        }
        {
          name = "pxe-uefi-arm64";
          test = "option[93].hex == 0x000b";
          boot-file-name = "netboot.xyz-arm64.efi";
          option-data = [
            {
              name = "boot-file-name";
              data = "netboot.xyz-arm64.efi";
            }
          ];
        }
      ];

      subnet4 = [
        {
          id = 1;
          subnet = "192.168.0.0/24";
          interface = "br-lan";
          next-server = "192.168.0.1";
          pools = [ { pool = "192.168.0.100 - 192.168.0.249"; } ];
          reservations = reservations.home;
          option-data = [
            {
              name = "routers";
              data = "192.168.0.1";
            }
            {
              name = "domain-name-servers";
              data = "192.168.0.1";
            }
            {
              name = "ntp-servers";
              data = "192.168.0.1";
            }
          ];
        }
      ];
    };
  };

  systemd.services.kea-dhcp4-server.serviceConfig = {
    Restart = lib.mkForce "always";
    RestartSec = 3;
    DynamicUser = lib.mkForce false;
    PrivateUsers = false;
    BindPaths = [
      "/var/lib/kea"
      "/run/kea"
    ];
    RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
      "AF_NETLINK"
      "AF_PACKET"
    ];
  };
  environment.etc."kea/dhcp4-server.conf".mode = "0444";
  lantian.harden.kea-dhcp4-server = {
    enable = "network";
    enableTripwire = true;
    etc.kea = true;
  };

  services.kea.dhcp6 = {
    enable = true;
    settings = {
      interfaces-config = {
        interfaces = [ "br-lan/fc00:192:168::1" ];
      };
      lease-database = {
        name = "/var/lib/kea/dhcp6.leases";
        persist = true;
        type = "memfile";
      };

      rebind-timer = 3600 * 6;
      renew-timer = 3600 * 3;
      valid-lifetime = 3600 * 12;

      # UEFI firmware reports its architecture in option 61 (RFC 5970). Subnet
      # option data outranks class option data, so the per-subnet bootfile-url
      # entries are class-tagged below instead of declaring the value here.
      client-classes = [
        {
          name = "pxe-uefi-arm64";
          test = "option[61].hex == 0x000b";
        }
      ];

      subnet6 = [
        {
          id = 1;
          subnet = "fc00:192:168::/64";
          interface = "br-lan";
          pools = [ { pool = "fc00:192:168::ff00 - fc00:192:168::ffff"; } ];
          option-data = [
            {
              name = "dns-servers";
              data = "fc00:192:168::1";
            }
            {
              name = "sntp-servers";
              data = "fc00:192:168::1";
            }
            {
              name = "bootfile-url";
              data = "tftp://[fc00:192:168::1]/netboot.xyz-arm64.efi";
              always-send = true;
              client-classes = [ "pxe-uefi-arm64" ];
            }
            {
              name = "bootfile-url";
              data = "tftp://[fc00:192:168::1]/netboot.xyz.efi";
              always-send = true;
            }
          ];
        }
      ];
    };
  };

  systemd.services.kea-dhcp6-server.serviceConfig = {
    Restart = lib.mkForce "always";
    RestartSec = 3;
    DynamicUser = lib.mkForce false;
    PrivateUsers = false;
    BindPaths = [
      "/var/lib/kea"
      "/run/kea"
    ];
    RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
      "AF_NETLINK"
      "AF_PACKET"
    ];
  };
  environment.etc."kea/dhcp6-server.conf".mode = "0444";
  lantian.harden.kea-dhcp6-server = {
    enable = "network";
    enableTripwire = true;
    etc.kea = true;
  };
}
