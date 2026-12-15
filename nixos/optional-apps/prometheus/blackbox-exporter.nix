{
  pkgs,
  lib,
  LT,
  config,
  ...
}:
let
  blackboxExporterHost = "${config.services.prometheus.exporters.blackbox.listenAddress}:${builtins.toString config.services.prometheus.exporters.blackbox.port}";

  httpMonitorTargets = [
    # Doesn't include main blog as that's monitored by UptimeRobot

    # Services under zhyi.xin
    "https://cache.zhyi.xin"
    "https://comments.zhyi.xin"
    "https://element.zhyi.xin"
    "https://flapalerted.zhyi.xin"
    "https://git.zhyi.xin"
    "https://lab.zhyi.xin"
    "https://lg.zhyi.xin"
    "https://login.zhyi.xin"
    "https://matrix.zhyi.xin/_matrix/client/versions"
    "https://tools.zhyi.xin"
    "https://whois.zhyi.xin"

    # Services under zhyi.xin
    "https://alert.zhyi.xin"
    "https://asf.zhyi.xin"
    # "https://books.zhyi.xin"
    "https://bitwarden.zhyi.xin"
    "https://cal.zhyi.xin"
    "https://dashboard.zhyi.xin"
    # 家庭 Web 入口：ISP 封 443 入向，公网走 :8443（见 hosts/router/firewall.nix）
    "https://jellyfin.zhyi.xin:8443"
    "https://lab.zhyi.xin"
    "https://netbox.zhyi.xin"
    "https://prometheus.zhyi.xin"
    "https://rss.zhyi.xin"
    "https://stats.zhyi.xin"
    # "https://tachidesk.zhyi.xin"
  ];

  axisnowHttpTargets = [
    "https://3amcloud.axisnow.zhyi.xin"
    "https://anti-ddos.axisnow.zhyi.xin"
    "https://axisnow.axisnow.zhyi.xin"
    "https://cloudbays.axisnow.zhyi.xin"
    "https://cloudleadinno.axisnow.zhyi.xin"
    "https://deepedge.axisnow.zhyi.xin"
    "https://dreamcloud.axisnow.zhyi.xin"
    "https://moack.axisnow.zhyi.xin"
    "https://starvm.axisnow.zhyi.xin"
    "https://xnet.axisnow.zhyi.xin"
  ];

  monitoredHosts = lib.filterAttrs (
    n: v: v.hasTag LT.tags.server && v.hasTag LT.tags.public-facing
  ) LT.hosts;

  # Cannot monitor self due to hairpin NAT issue
  monitoredHostsExceptSelf = lib.filterAttrs (n: v: n != config.networking.hostName) monitoredHosts;

  httpPublicFacingHosts = lib.mapAttrsToList (n: v: "https://${n}.zhyi.xin") monitoredHosts;

  publicFacingHostsExceptSelf =
    port:
    lib.mapAttrsToList (
      n: v: "${n}.zhyi.xin" + lib.optionalString (port != null) ":${builtins.toString port}"
    ) monitoredHostsExceptSelf;

  relabelConfigs = [
    {
      source_labels = [ "__address__" ];
      target_label = "__param_target";
    }
    {
      source_labels = [ "__param_target" ];
      target_label = "instance";
    }
    {
      target_label = "__address__";
      replacement = blackboxExporterHost;
    }
  ];

  canaryIPv4Targets = lib.mapAttrsToList (_: v: "${v.public.IPv4}:${LT.portStr.FirewallCanary}") (
    lib.filterAttrs (_: v: v.public.IPv4 != null) LT.otherHosts
  );

  canaryIPv6Targets = lib.flatten (
    lib.mapAttrsToList (
      _: v:
      lib.optional (v.public.IPv6 != null) "[${v.public.IPv6}]:${LT.portStr.FirewallCanary}"
      ++ lib.optional (v.public.IPv6Alt != null) "[${v.public.IPv6Alt}]:${LT.portStr.FirewallCanary}"
    ) LT.otherHosts
  );
in
{
  services.prometheus.exporters.blackbox = {
    enable = true;
    port = LT.port.Prometheus.BlackboxExporter;
    listenAddress = "127.0.0.1";
    # 探针日志默认 INFO 级，https_2xx 的 OAuth 重定向每轮都要打两条；exporter 自身日志不受影响。
    extraFlags = [ "--log.prober=error" ];
    configFile = pkgs.writeText "config.yaml" (
      builtins.toJSON {
        modules = {
          https_2xx = {
            prober = "http";
            timeout = "15s";
            http = {
              fail_if_not_ssl = true;
              valid_status_codes = [
                200
                204
                206
                301
                302
                303
                304
                307
                308
                401
              ];
              follow_redirects = false;
            };
          };
          dns = {
            prober = "dns";
            timeout = "15s";
            dns = {
              query_name = "zhyi.dn42";
              query_type = "A";
            };
          };
          gopher = {
            prober = "tcp";
            timeout = "15s";
            tcp.query_response = [
              { send = "/\r\n"; }
              { expect = "gopher\\.zhyi\\."; }
            ];
          };
          whois = {
            prober = "tcp";
            timeout = "15s";
            tcp.query_response = [
              { send = "AS4242423712\r\n"; }
              { expect = "ZHYI-DN42"; }
            ];
          };
          firewall_canary_ipv4 = {
            prober = "tcp";
            timeout = "10s";
            tcp.preferred_ip_protocol = "ip4";
          };
          firewall_canary_ipv6 = {
            prober = "tcp";
            timeout = "10s";
            tcp.preferred_ip_protocol = "ip6";
          };
        };
      }
    );
  };

  services.victoriametrics.prometheusConfig.scrape_configs = [
    {
      job_name = "blackbox_exporter";
      static_configs = [ { targets = [ blackboxExporterHost ]; } ];
    }
    {
      job_name = "https_2xx";
      scrape_interval = "1m";
      metrics_path = "/probe";
      params.module = [ "https_2xx" ];
      static_configs = [ { targets = httpMonitorTargets ++ httpPublicFacingHosts; } ];
      relabel_configs = relabelConfigs;
    }
    {
      job_name = "axisnow_https_2xx";
      scrape_interval = "1h";
      metrics_path = "/probe";
      params.module = [ "https_2xx" ];
      static_configs = [ { targets = axisnowHttpTargets; } ];
      relabel_configs = relabelConfigs;
    }
    {
      job_name = "dns";
      scrape_interval = "1m";
      metrics_path = "/probe";
      params.module = [ "dns" ];
      static_configs = [ { targets = publicFacingHostsExceptSelf null; } ];
      relabel_configs = relabelConfigs;
    }
    {
      job_name = "gopher";
      scrape_interval = "1m";
      metrics_path = "/probe";
      params.module = [ "gopher" ];
      static_configs = [ { targets = publicFacingHostsExceptSelf 70; } ];
      relabel_configs = relabelConfigs;
    }
    {
      job_name = "whois";
      scrape_interval = "1m";
      metrics_path = "/probe";
      params.module = [ "whois" ];
      static_configs = [ { targets = publicFacingHostsExceptSelf 43; } ];
      relabel_configs = relabelConfigs;
    }
    {
      job_name = "firewall_canary_ipv4";
      scrape_interval = "1m";
      metrics_path = "/probe";
      params.module = [ "firewall_canary_ipv4" ];
      static_configs = [ { targets = canaryIPv4Targets; } ];
      relabel_configs = relabelConfigs;
    }
    {
      job_name = "firewall_canary_ipv6";
      scrape_interval = "1m";
      metrics_path = "/probe";
      params.module = [ "firewall_canary_ipv6" ];
      static_configs = [ { targets = canaryIPv6Targets; } ];
      relabel_configs = relabelConfigs;
    }
  ];

  services.vmalert.instances."".rules.groups = [
    {
      name = "blackbox_exporter";
      rules = [
        {
          alert = "https_2xx_web_service_failed";
          expr = ''probe_success{job="https_2xx"} == 0'';
          for = "15m";
          labels.severity = "warning";
          annotations = {
            summary = "⚠️ {{$labels.alias}}: Web service {{$labels.name}} failed.";
            description = "{{$labels.alias}} is not returning status code 200 for {{$labels.name}}.";
          };
        }
        {
          alert = "dns_service_failed";
          expr = ''probe_success{job="dns"} == 0'';
          for = "15m";
          labels.severity = "warning";
          annotations = {
            summary = "⚠️ {{$labels.alias}}: DNS service {{$labels.name}} failed.";
            description = "{{$labels.alias}} is not returning DNS response for {{$labels.name}}.";
          };
        }
        {
          alert = "gopher_service_failed";
          expr = ''probe_success{job="gopher"} == 0'';
          for = "15m";
          labels.severity = "warning";
          annotations = {
            summary = "⚠️ {{$labels.alias}}: Gopher service {{$labels.name}} failed.";
            description = "{{$labels.alias}} is not returning Gopher response for {{$labels.name}}.";
          };
        }
        {
          alert = "whois_service_failed";
          expr = ''probe_success{job="whois"} == 0'';
          for = "15m";
          labels.severity = "warning";
          annotations = {
            summary = "⚠️ {{$labels.alias}}: WHOIS service {{$labels.name}} failed.";
            description = "{{$labels.alias}} is not returning WHOIS response for {{$labels.name}}.";
          };
        }
        {
          alert = "firewall_canary_port_open";
          expr = ''probe_success{job=~"firewall_canary_.+"} == 1'';
          for = "5m";
          labels.severity = "critical";
          annotations = {
            summary = "🔥 Firewall canary port ${LT.portStr.FirewallCanary} is reachable on {{$labels.instance}}.";
            description = "A firewall is no longer blocking TCP port ${LT.portStr.FirewallCanary} on {{$labels.instance}}.";
          };
        }
      ];
    }
  ];

  systemd.services."prometheus-blackbox-exporter".serviceConfig = {
    RestartSec = "5s";
  };
  lantian.harden.prometheus-blackbox-exporter = {
    enable = true;
    enableTripwire = true;
  };
}
