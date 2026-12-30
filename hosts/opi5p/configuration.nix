{
  config,
  lib,
  LT,
  pkgs,
  utils,
  ...
}:
let
  hydraProxy = LT.proxyEnvironment // {
    HTTP_PROXY = "http://${LT.hosts.chromebox.interconnect.IPv4}:7892";
    HTTPS_PROXY = "http://${LT.hosts.chromebox.interconnect.IPv4}:7892";
    http_proxy = "http://${LT.hosts.chromebox.interconnect.IPv4}:7892";
    https_proxy = "http://${LT.hosts.chromebox.interconnect.IPv4}:7892";
  };

  v2rayConf = {
    inbounds = [
      {
        listen = LT.this.interconnect.IPv4;
        port = LT.port.V2Ray.SocksClient;
        protocol = "socks";
        settings.udp = true;
        sniffing = {
          destOverride = [
            "http"
            "tls"
            "quic"
          ];
          enabled = true;
        };
        tag = "inbound";
      }
      {

        listen = LT.this.interconnect.IPv4;
        port = LT.port.V2Ray.HttpClient;
        protocol = "http";
        sniffing = {
          destOverride = [
            "http"
            "tls"
            "quic"
          ];
          enabled = true;
        };
        tag = "inbound-http";
      }
    ];
    log = {
      access = "none";
      loglevel = "warning";
    };
    outbounds = [
      {
        protocol = "vless";
        settings.vnext = [
          {
            address = LT.publicIPv4For "tencent";
            port = 443;
            users = [
              {
                id = {
                  _secret = config.sops.secrets.v2ray-key.path;
                };
                encryption = "none";
              }
            ];
          }
        ];
        streamSettings =
          let
            network = "xhttp";
            security = "tls";
            tlsSettings = {
              serverName = "tencent.zhyi.xin";
              fingerprint = "firefox";
            };
            xhttpSettings = {
              host = "tencent.zhyi.xin";
              path = "/lumine";
              xmux = {
                maxConcurrency = 128;
                hMaxRequestTimes = 86400;
                hMaxReusableSecs = 86400;
              };
            };
          in
          {
            inherit network security tlsSettings;
            xhttpSettings = xhttpSettings // {
              mode = "stream-up";
              downloadSettings = {
                address = LT.publicIPv4For "tencent";
                port = 443;
                inherit
                  network
                  security
                  tlsSettings
                  xhttpSettings
                  ;
              };
            };
          };
        tag = "proxy";
      }
      {
        protocol = "freedom";
        settings.domainStrategy = "UseIPv4";
        tag = "direct";
      }
      {
        protocol = "blackhole";
        settings.response.type = "none";
        tag = "block";
      }
    ];
    policy.levels."0" = {
      connIdle = 86400;
      downlinkOnly = 0;
      uplinkOnly = 0;
    };
    routing = {
      balancers = [ ];
      domainStrategy = "IPOnDemand";

      rules = [
        {
          outboundTag = "block";
          protocol = [ "bittorrent" ];
          type = "field";
        }
        {
          domain = [
            "geosite:category-ads"
            "geosite:category-ads-all"
          ];
          outboundTag = "block";
          type = "field";
        }
        {
          domain = [
            "geosite:private"
            "geosite:cn"
            "category-games@cn"
          ];
          outboundTag = "direct";
          type = "field";
        }
        {
          ip = [
            "geoip:private"
            "geoip:cn"
          ];
          outboundTag = "direct";
          type = "field";
        }
      ];
    };
  };

in
{
  imports = [
    ../../nixos/server.nix
    ../../nixos/optional-apps/wgmesh-link-selfheal.nix

    ./hardware-configuration.nix
    ./media-center.nix
    ./public-vhosts.nix
    ./shares.nix

    ../../nixos/client-components/multicast-dns.nix

    ../../nixos/hardware/rockchip/accelerator-metrics.nix
    ../../nixos/optional-apps/food-dashboard.nix
    ../../nixos/optional-apps/frigate-rockchip.nix
    ../../nixos/optional-apps/ignis.nix
    # ../../nixos/optional-apps/microsoft-rewards-script.nix
    ../../nixos/optional-apps/ncps-client.nix
    ../../nixos/optional-apps/nix-distributed.nix
    ../../nixos/optional-apps/one-kvm.nix
    ../../nixos/optional-apps/redroid-rk3588.nix
    ../../nixos/optional-apps/sftp-server.nix
    ../../nixos/optional-apps/stun.nix
    ../../nixos/optional-apps/syncthing
    ../../nixos/optional-apps/webdav.nix
    ../../nixos/optional-apps/ws-scrcpy.nix
  ];

  sops.secrets =
    lib.genAttrs [ "v2ray-key" ] (_: {
      sopsFile = LT.secret "common/v2ray.yaml";
      owner = "v2ray";
      group = "v2ray";
    })
    // {
      hydra-queue-runner-token = {
        sopsFile = LT.secret "hydra.yaml";
        mode = "0440";
        group = "hydra";
      };
    };

  systemd.services.v2ray = {
    description = "v2ray Daemon";
    after = [
      "network.target"
      "sops-install-secrets.service"
    ];
    requires = [ "sops-install-secrets.service" ];
    wantedBy = [ "multi-user.target" ];
    environment =
      let
        assets = pkgs.symlinkJoin {
          name = "v2ray-assets";
          paths = with pkgs; [
            v2ray-geoip
            v2ray-domain-list-community
          ];
        };
      in
      {
        V2RAY_LOCATION_ASSET = "${assets}/share/v2ray";
        XRAY_LOCATION_ASSET = "${assets}/share/v2ray";
      };
    script = ''
      rm -f /run/v2ray/v2ray.sock

      ${utils.genJqSecretsReplacementSnippet v2rayConf "/run/v2ray/config.json"}

      exec ${lib.getExe pkgs.xray} -config /run/v2ray/config.json
    '';
    serviceConfig = {
      User = "v2ray";
      Group = "v2ray";
      RuntimeDirectory = "v2ray";
      Restart = "always";
      RestartSec = 5;

      PrivateUsers = false;
      BindReadOnlyPaths = [ "/run" ];
    };
  };
  lantian.backup = {
    enable = true;
    resticRepos = [ "home" ];
  };

  lantian.harden.v2ray.enable = true;

  users.users.v2ray = {
    group = "v2ray";
    isSystemUser = true;
  };
  users.groups.v2ray = { };

  environment.variables = LT.proxyEnvironment // {
    GOPROXY = "https://goproxy.cn,direct";
    NO_PROXY = "${LT.proxyBypass},.m-team.cc,.m-team.io,api.m-team.io";
    no_proxy = "${LT.proxyBypass},.m-team.cc,.m-team.io,api.m-team.io";
  };

  systemd.services.nix-daemon.environment = hydraProxy // {
    GOPROXY = "https://goproxy.cn,direct";
  };

  nix.buildMachines =
    let
      mk = n: maxJobs: features: {
        inherit (LT.hosts.${n}) system;
        hostName = "${n}.zhyi.xin";
        protocol = "ssh-ng";
        speedFactor = LT.hosts.${n}.cpuThreads;
        sshKey = config.sops.secrets.nix-ssh-privkey.path;
        sshUser = "nix-ssh";
        inherit maxJobs;
        supportedFeatures = features;
        mandatoryFeatures = [ ];
      };
    in
    [

      (mk "ml-builder" 1 [ "aarch64-cross" ])
      (mk "ml-builder" 1 [
        "big-parallel"
        "aarch64-cross"
      ])
    ];

  services.hydra-builder = {
    enable = true;
    authorizationFile = config.sops.secrets.hydra-queue-runner-token.path;
    queueRunnerAddr = "http://${LT.hosts.ml-builder.interconnect.IPv4}:${LT.portStr.Hydra.QueueRunnerGRPC}";
    settings = {
      # 16 GiB total: firefox-sized builds OOM-killed the whole host at 8x8.
      maxJobs = 2;
      buildCores = 4;
      speedFactor = 10;
      systems = [ "aarch64-linux" ];
      supportedFeatures = [ "kvm" ];
    };
  };

  systemd.services.hydra-builder = {
    requires = [ "sops-install-secrets.service" ];
    after = [ "sops-install-secrets.service" ];
  };

  lantian.qemu-user-static-binfmt.enable = lib.mkForce false;

  fileSystems."/var/cache/nix" = {
    device = "tmpfs";
    fsType = "tmpfs";
    options = [
      "mode=0755"
      "nodev"
      "nosuid"
      "size=8G"
    ];
  };
  systemd.services.nix-daemon.unitConfig.RequiresMountsFor = [ "/var/cache/nix" ];

  systemd.network.links."10-opi5p-lan0" = {
    matchConfig.PermanentMACAddress = "c0:74:2b:ff:5c:fd";
    linkConfig.Name = "lan0";
  };
  systemd.network.links."10-opi5p-lan1" = {
    matchConfig.PermanentMACAddress = "c0:74:2b:ff:5c:fc";
    linkConfig.Name = "lan1";
  };

  systemd.network.netdevs.bond0 = {
    netdevConfig = {
      Kind = "bond";
      Name = "bond0";
      MACAddress = "c0:74:2b:ff:5c:fc";
    };
    bondConfig = {
      Mode = "balance-xor";
      TransmitHashPolicy = "layer3+4";
      MIIMonitorSec = "100ms";
    };
  };

  systemd.network.networks.lan0 = {
    matchConfig.PermanentMACAddress = "c0:74:2b:ff:5c:fd";
    networkConfig.Bond = "bond0";
  };

  systemd.network.networks.lan1 = {
    matchConfig.PermanentMACAddress = "c0:74:2b:ff:5c:fc";
    networkConfig.Bond = "bond0";
  };

  systemd.network.networks.bond0 = {
    matchConfig.Name = "bond0";
    address = [ "${LT.this.interconnect.IPv4}/24" ];
    dns = [ "192.168.0.1" ];
    domains = [ "zhyi.xin" ];
    networkConfig.IPv6AcceptRA = "yes";
    routes = [
      {
        Destination = "0.0.0.0/0";
        Gateway = "192.168.0.1";
      }
    ];
  };

  boot.supportedFilesystems = [ "nfs" ];

  # 家庭 LAN 直连入口：入向全部落在 eth0（WAN 前缀），白名单模型下需显式登记。
  lantian.firewall.zones =
    let
      directPorts = {
        "${LT.portStr.HTTPSAlt}".type = "local";
        "${LT.portStr.FrigateAPI}".type = "local";
        "${LT.portStr.Frigate}".type = "local";
        "${LT.portStr.OneKVMHTTPS}".type = "local";
        "${LT.portStr.Go2rtc}".type = "local";
        "${LT.portStr.Go2rtcRTSP}".type = "local";
        "${LT.portStr.Go2rtcRTSPAlt}".type = "local";
        "8081".type = "local";
      };
    in
    {
      WAN.ports = directPorts;
      LAN.ports = directPorts;
      LTNET.ports = directPorts;
      LAN.tcpPorts = {
        "${LT.portStr.V2Ray.SocksClient}".type = "local";
        "${LT.portStr.V2Ray.HttpClient}".type = "local";
      };
      LTNET.tcpPorts = {
        "${LT.portStr.V2Ray.SocksClient}".type = "local";
        "${LT.portStr.V2Ray.HttpClient}".type = "local";
      };
    };
  environment.systemPackages = [ pkgs.nfs-utils ];

  fileSystems."/mnt/storage" = {
    device = "192.168.0.40:/nixos";
    fsType = "nfs";
    options = [
      "_netdev"
      "nofail"
      "noatime"
      "noauto"
      "hard"
      "vers=4.1"
      "nconnect=16"
      "x-systemd.automount"
      "x-systemd.mount-timeout=30s"
    ];
  };

  systemd.units."mnt-storage.mount" = {
    overrideStrategy = "asDropin";
    text = ''
      [Unit]
      StartLimitIntervalSec=0
      # 开机时本挂载会被 phpfpm 等服务经 RequiresMountsFor 强制拉起，
      # NFS 须等 LAN 地址就绪后再挂，否则 nginx 依赖链开机雪崩
      After=network-addresses-bond0.service
    '';
  };

  fileSystems."/run/syncthing-files".options = lib.mkForce [
    "bind"
    "_netdev"
  ];

  lantian.one-kvm.enable = true;
  lantian.one-kvm.initialConfig = {
    enable = true;
    settings = {
      video = {
        device = "/dev/video0";
        fps = 60;
      };
      hid.backend = "otg";

      stream = {
        mode = "webrtc";
        stun_server = "stun:${LT.this.ltnet.IPv4}:${LT.portStr.Stun}";
      };
    };
  };

  lantian.redroid.enable = false;
  security.lsm = [ "selinux" ];
  boot.kernel.sysctl."kernel.unprivileged_bpf_disabled" = lib.mkForce 0;
  boot.kernelModules = lib.mkOverride 40 [
    "dwmac_motorcomm"
    "r8169"
    "wireguard"
    "ip_tables"
    "iptable_filter"
    "iptable_mangle"
    "iptable_nat"
    "ip6_tables"
    "ip6table_filter"
    "ip6table_mangle"
    "dm_mod"
  ];

  systemd.services.podman-mftos = {
    description = "MFTOS Q12 Reference";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    path = with pkgs; [
      podman
      gawk
      gnugrep
      glibc.bin
      iproute2
    ];
    environment = {
      MFTOS_IMAGE = "d6307fd470def41e6a88ab916ec18a53312b0b02b57396b464640706be7e6d03";
      MFTOS_STATE = "/nix/persistent/var/lib/mftos/mftos-q12-5";
    };
    preStart = ''
      test -c /dev/mali0
      test -s /root/.android/adbkey.pub
      test -s "$MFTOS_STATE/controller.pub"
      podman image exists "$MFTOS_IMAGE"
      for attempt in $(seq 1 60); do
        if ip -4 address show | grep -F 'inet ${LT.this.interconnect.IPv4}/24'; then exit 0; fi
        sleep 1
      done
      exit 1
    '';
    script = ''
      set -euo pipefail
      cd "$MFTOS_STATE"
      if [[ -d data ]]; then test "$(<variant)" = reference; fi
      otp=/sys/bus/nvmem/devices/rockchip-otp0
      test "$(od -An -tx1 "$otp/of_node/id@7/reg" | tr -d ' \n')" = 0000000700000010
      serial=$({ printf 'MFTOS/v1/5:'; dd if="$otp/nvmem" bs=1 skip=7 count=16 status=none; } | sha256sum | cut -c1-16)
      if [[ -f serial ]]; then
        test "$(<serial)" = "$serial"
      else
        printf '%s\n' "$serial" > serial
      fi
      if [[ ! -d data ]]; then
        printf 'reference\n' > variant
        install -d -m 0771 -o 1000 -g 1000 data
      fi
      install -d -m 0755 empty-input
      podman rm -f mftos-q12-5 >/dev/null 2>&1 || true
      awk 'NF && !seen[$1]++' controller.pub /root/.android/adbkey.pub > adb_keys
      chmod 0644 adb_keys

      binder=$(awk '$2 == "binder" {print $1}' /proc/devices)
      [[ $binder =~ ^[0-9]+$ ]]
      heaps=(
        --device=/dev/dma_heap/system:/dev/dma_heap/system-dma32
        --device=/dev/dma_heap/system-uncached:/dev/dma_heap/system-uncached-dma32
      )

      exec podman run --rm --pull=never --name mftos-q12-5 --hostname mftos-q12-5 --systemd=false \
        --security-opt label=disable --security-opt seccomp=unconfined \
        --cap-add=ALL --cap-drop=SYS_TIME,SYS_RAWIO \
        --cgroupns=private --pid=private --pids-limit=16384 --memory=4g --cpus=4 \
        --network=bridge --no-hosts --dns=none -p 127.0.0.1:5555:5555 -p ${LT.this.interconnect.IPv4}:5555:5555 \
        -p 127.0.0.1:30000:5555/tcp -p ${LT.this.interconnect.IPv4}:30000:5555/tcp \
        -p 127.0.0.1:30001:9082/tcp -p ${LT.this.interconnect.IPv4}:30001:9082/tcp \
        -p 127.0.0.1:30002:9083/tcp -p ${LT.this.interconnect.IPv4}:30002:9083/tcp \
        -p 127.0.0.1:30003:10000/tcp -p ${LT.this.interconnect.IPv4}:30003:10000/tcp \
        -p 127.0.0.1:30004:10001/udp -p ${LT.this.interconnect.IPv4}:30004:10001/udp \
        -p 127.0.0.1:30005:10006/tcp -p ${LT.this.interconnect.IPv4}:30005:10006/tcp \
        -p 127.0.0.1:30006:10007/udp -p ${LT.this.interconnect.IPv4}:30006:10007/udp \
        -p 127.0.0.1:30007:10008/tcp -p ${LT.this.interconnect.IPv4}:30007:10008/tcp \
        -p 127.0.0.1:30008:10008/udp -p ${LT.this.interconnect.IPv4}:30008:10008/udp \
        --device=/dev/net/tun --device=/dev/fuse --device=/dev/mali0 --device=/dev/dri \
        --device=/dev/mpp_service --device=/dev/rga --device=/dev/dma_heap "''${heaps[@]}" \
        --device=/dev/loop-control --device=/dev/mapper/control \
        --device-cgroup-rule="b 7:* rwm" --device-cgroup-rule="b 252:* rwm" --device-cgroup-rule="c 10:236 rw" \
        --device-cgroup-rule="c $binder:* rw" \
        --tmpfs /mnt:rw,nosuid,nodev,mode=0755 --tmpfs /metadata:rw,nosuid,nodev,mode=0755 \
        --tmpfs /linkerconfig:rw,mode=0755 --tmpfs /apex:rw,mode=0755 \
        --tmpfs /debug_ramdisk:rw,nosuid,nodev,mode=0755 --tmpfs /second_stage_resources:rw,nosuid,nodev,mode=0755 \
        -v /sys/firmware/devicetree/base/compatible:/mftos/compatible:ro \
        -v "$MFTOS_STATE/empty-input:/dev/input:ro" \
        -v "$MFTOS_STATE/data:/data:rw,rprivate" -v "$MFTOS_STATE/adb_keys:/adb_keys:ro" \
        "$MFTOS_IMAGE" androidboot.selinux=permissive androidboot.use_memfd=1 androidboot.dobox_tag=mftos-q12-5 androidboot.serialno="$serial" \
        androidboot.dobox_width=720 androidboot.dobox_height=1280 androidboot.dobox_dpi=320 androidboot.dobox_fps=60 \
        androidboot.dobox_c2=4 androidboot.redroid_fake_wifi=1 androidboot.redroid_fake_wifi_ssid=MFTOS \
        androidboot.redroid_fake_wifi_mac=02:4d:46:54:00:05 androidboot.redroid_fake_wifi_bssid=02:4d:46:54:ff:01
    '';
    serviceConfig = {
      ExecStop = "${pkgs.podman}/bin/podman stop -t 90 mftos-q12-5";
      Restart = "always";
      RestartSec = 10;
      TimeoutStartSec = 300;
      TimeoutStopSec = 120;
      KillMode = "mixed";
    };
    postStart = ''
      for attempt in $(seq 1 90); do
        if podman exec mftos-q12-5 /system/bin/getprop sys.boot_completed 2>/dev/null | grep -qx 1; then
          podman exec mftos-q12-5 /system/bin/sh -ec '
            export PATH=/system/bin:/vendor/bin
            settings put global restricted_networking_mode 0
            settings put global auto_time_zone 0
            setprop persist.sys.timezone "${config.time.timeZone}"
            chmod 666 /dev/mpp_service /dev/rga
            ip rule add pref 23000 to 192.168.0.0/16 lookup 1002 || true
          '
          exit 0
        fi
        sleep 2
      done
      exit 1
    '';
  };

  systemd.services.myt-panel-sdk = {
    description = "MYT Panel host SDK API shim";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig = {
      Restart = "always";
      RestartSec = "5s";
      ExecStart = "${pkgs.python3}/bin/python3 ${pkgs.writeText "myt-panel-sdk-shim.py" ''
        import json
        from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
        from urllib.parse import urlparse

        CONTAINER = "mftos-q12-5"
        INDEX = 1

        def device_info():
            return {
                "version": "4.1.2", "model": "RK3588", "deviceId": "mftos-q12-reference",
                "ip": "192.168.0.62", "hwaddr": "00:00:00:00:00:00", "speed": "1000",
                "cputemp": 45, "memuse": 2048, "memtotal": 4096, "mmcuse": 100,
                "mmctotal": 1000, "sysuptime": "0", "mmcmodel": "nvme", "mmctemp": 35,
                "mmcread": 0, "mmcwrite": 0, "cpuload": "0.1",
            }

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, fmt, *args):
                print(self.command, self.path, flush=True)
            def reply(self, obj, code=200):
                data = json.dumps(obj).encode()
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
            def do_GET(self):
                p = urlparse(self.path).path
                if p == "/android":
                    item = {
                        "name": CONTAINER, "indexNum": INDEX, "status": "running",
                        "image": "localhost/mftos/rk3588:Q12_reference",
                        "created": "2026-12-29T03:06:28+08:00", "country": "CN",
                        "width": 720, "height": 1280, "dpi": 320,
                    }
                    self.reply({"code": 0, "msg": "ok", "data": {"list": [item]}})
                elif p == "/info/device":
                    self.reply({"code": 0, "msg": "ok", "data": device_info()})
                elif p == "/info":
                    self.reply({"code": 0, "msg": "ok", "data": {"version": "4.1.2", "currentVersion": "4.1.2", "latestVersion": "4.1.2"}})
                else:
                    self.reply({"code": 0, "msg": "ok", "data": {"list": []}})
            def do_POST(self):
                ln = int(self.headers.get("Content-Length", "0") or 0)
                if ln:
                    self.rfile.read(ln)
                self.reply({"code": 0, "msg": "ok", "data": {}})
            do_PUT = do_POST
            do_DELETE = do_POST

        if __name__ == "__main__":
            print("myt-panel-sdk shim listening on 127.0.0.1:8000", flush=True)
            ThreadingHTTPServer(("127.0.0.1", 8000), Handler).serve_forever()
      ''}";
    };
  };

  systemd.services.myt-panel = {
    description = "MYT Panel (official web-client)";
    wantedBy = [ "multi-user.target" ];
    wants = [
      "network-online.target"
      "myt-panel-sdk.service"
    ];
    after = [
      "network-online.target"
      "myt-panel-sdk.service"
    ];
    serviceConfig = {
      Type = "simple";
      WorkingDirectory = "/nix/persistent/var/lib/myt-panel";
      ExecStart = "/nix/persistent/var/lib/myt-panel/myt-panel -port 8081 -update-url http://127.0.0.1:9";
      Restart = "always";
      RestartSec = "5s";
      Environment = [ "TZ=${config.time.timeZone}" ];
      LimitNOFILE = 65535;
      ReadWritePaths = [ "/nix/persistent/var/lib/myt-panel" ];
    };
  };

  lantian.harden.myt-panel-sdk = {
    enable = true;
    enableConfinement = false;
  };
  lantian.harden.myt-panel = {
    enable = true;
    enableConfinement = false;
  };

  lantian.ws-scrcpy.enable = true;
  lantian.ws-scrcpy.adbHosts = [
    "192.168.0.62:5555"
    "192.168.0.66:5555"
    "192.168.0.41:5555"
  ];

  lantian.nginxVhosts."dav.zhyi.xin" = {
    locations."/" = {
      proxyPass = "http://unix:/run/webdav/webdav.sock";
      proxyNoTimeout = true;
      enableBasicAuth = true;
    };
    sslCertificate = "lets-encrypt-zhyi.xin";
    noIndex.enable = true;
  };

  lantian.food-dashboard = {
    enable = true;
    sslCertificate = "lets-encrypt-opi5p.zhyi.xin";
    caldavUrl = "https://cal.zhyi.xin";
    caldavUser = "zhyi";
    caldavPasswordFile = config.sops.secrets.default-pw.path;
    caldavCalendar = "/zhyi/calendar/";
    # 停摆告警：推送指标交给 node-exporter 的 textfile collector
    # （rockchip/accelerator-metrics.nix 已开同名目录与采集器）
    textfilePath = "/var/lib/node-exporter-textfile/epd-food.prom";
  };

  # node-exporter 被 lantian.harden 关在 chroot 里，真实 /var/lib 看不到，
  # textfile 目录必须显式绑进去（否则采集器报 no such file or directory）。
  systemd.services.prometheus-node-exporter.serviceConfig.BindReadOnlyPaths = [
    "/var/lib/node-exporter-textfile"
  ];

  lantian.frigate = {
    enable = true;
    mqttHost = LT.hosts.chromebox.ltnet.IPv4;
    cameras = {
      bedroom = {
        rtspUrl = "rtsp://admin:${
          config.sops.placeholder."frigate-bedroom-pw"
        }@192.168.0.104:554/cam/realmonitor?channel=1&subtype=0&unicast=true&proto=Onvif";
        detectRtspUrl = "rtsp://admin:${
          config.sops.placeholder."frigate-bedroom-pw"
        }@192.168.0.104:554/cam/realmonitor?channel=1&subtype=1&unicast=true&proto=Onvif";
        detectWidth = 640;
        detectHeight = 480;
        onvifHost = "192.168.0.104";
        zones.cat-area.coordinates = "0.13,0.18,0.87,0.18,0.87,0.83,0.13,0.83";
      };
      livingroom = {
        rtspUrl = "rtsp://admin:${
          config.sops.placeholder."frigate-livingroom-pw"
        }@192.168.0.115:554/cam/realmonitor?channel=1&subtype=0&unicast=true&proto=Onvif";
        detectRtspUrl = "rtsp://admin:${
          config.sops.placeholder."frigate-livingroom-pw"
        }@192.168.0.115:554/cam/realmonitor?channel=1&subtype=1&unicast=true&proto=Onvif";
        detectWidth = 640;
        detectHeight = 480;
        onvifHost = "192.168.0.115";
        zones.cat-area.coordinates = "0.13,0.18,0.87,0.18,0.87,0.83,0.13,0.83";
      };
    };
  };

  lantian.nginxPublicHttps.enable = true;

  lantian.nginxVhosts."linkr.opi5p.zhyi.xin" = {
    locations = {
      "/" = {
        proxyPass = "http://192.168.0.42";
        proxyWebsockets = true;
        proxyNoTimeout = true;
      };
    };

    accessibleBy = "private";

    sslCertificate = "lets-encrypt-opi5p.zhyi.xin";
    noIndex.enable = true;
  };

  nix.settings.plugin-files = lib.mkForce [ ];

  # Static binary cache endpoint backing LT.constants.nix.substituters, served
  # by the fleet-wide lab local vhost (nixos/common-apps/nginx/vhost-lab.nix).
  # Narinfos are exported here by nix copy --to file:// (population is
  # operator-driven); the nix-cache-info file makes the URL a valid cache so
  # fleet hosts stop logging "does not appear to be a binary cache".
  systemd.tmpfiles.rules = [
    "d /nix/persistent/var/lib/myt-panel 0755 root root -"
    "d /var/www/lab.${config.networking.hostName}.zhyi.xin/nix-static-file-cache 0755 root root -"
    "C+ /var/www/lab.${config.networking.hostName}.zhyi.xin/nix-static-file-cache/nix-cache-info 0444 root root - ${pkgs.writeText "nix-cache-info" ''
      StoreDir: /nix/store
      WantMassQuery: 1
      Priority: 40
    ''}"
  ];
}
