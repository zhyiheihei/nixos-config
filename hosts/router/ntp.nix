{ LT, ... }:
{
  # ntpd-rs only serves clients once a [[server]] section exists, and then it
  # answers every client that can reach it; the rules below limit it to the LAN.
  services.ntpd-rs.settings.server = [
    { listen = "0.0.0.0:${LT.portStr.NTP}"; }
    { listen = "[::]:${LT.portStr.NTP}"; }
  ];

  lantian.firewall.chains.FILTER_INPUT.rules = [
    {
      priority = LT.firewallPriorities.early;
      text = ''iifname "br-lan" udp dport ${LT.portStr.NTP} accept'';
    }
    {
      # The LAN zone accepts all input by policy, so NTP is closed explicitly
      # on every other interface instead of relying on the default reject.
      priority = LT.firewallPriorities.preService;
      text = "udp dport ${LT.portStr.NTP} drop";
    }
  ];
}
