{
  lib,
  pkgs,
  ...
}:
let
  script = pkgs.writeShellScript "wgmesh-link-selfheal" ''
    set -u
    export PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.gawk
        pkgs.iproute2
        pkgs.wireguard-tools
      ]
    }
    state=/run/wgmesh-link-selfheal
    mkdir -p "$state"
    now=$(date +%s)
    for path in /sys/class/net/wgmesh*; do
      [ -e "$path" ] || continue
      iface=$(basename "$path")
      handshake=$(wg show "$iface" latest-handshakes 2>/dev/null | awk '{print $2}' | sort -nr | head -n 1)
      if [ -n "$handshake" ] && [ "$handshake" -gt 0 ] 2>/dev/null && [ $((now - handshake)) -le 180 ]; then
        if [ -e "$state/$iface.down" ]; then
          for family in 4 6; do
            saved="$state/$iface.v$family"
            if [ -s "$saved" ]; then
              while IFS= read -r line; do
                [ -n "$line" ] || continue
                set -- $line
                prefix=$1
                shift
                ip -$family route replace "$prefix" dev "$iface" "$@" || true
              done < "$saved"
            fi
            rm -f "$saved"
          done
          rm -f "$state/$iface.down"
          echo "wgmesh-link-selfheal: $iface handshake fresh, restored static routes"
        fi
      else
        if [ ! -e "$state/$iface.down" ]; then
          touch "$state/$iface.down"
          echo "wgmesh-link-selfheal: $iface handshake stale, withdrawing static routes"
        fi
        for family in 4 6; do
          saved="$state/$iface.v$family"
          current="$state/$iface.v$family.new"
          if [ "$family" = 4 ]; then
            pattern='^198[.](18|19)[.]'
          else
            pattern='^fdd8:1938:4e88:'
          fi
          ip -$family route show dev "$iface" proto static 2>/dev/null | awk -v p="$pattern" '$1 ~ p' > "$current" || true
          if [ -s "$current" ]; then
            mv "$current" "$saved"
            while IFS= read -r line; do
              [ -n "$line" ] || continue
              ip -$family route del $line || true
            done < "$saved"
          else
            rm -f "$current"
          fi
        done
      fi
    done
  '';
in
{
  systemd.services.wgmesh-link-selfheal = {
    description = "Withdraw static wgmesh routes for stale WireGuard handshakes";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = script;
    };
  };

  systemd.timers.wgmesh-link-selfheal = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "60s";
      OnUnitActiveSec = "15s";
      AccuracySec = "5s";
    };
  };
}
