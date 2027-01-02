#!/usr/bin/env bash

set -euo pipefail
IFACE=eno1

cat > /root/disable-e1000e-s0ix.sh <<'EOF'
#!/bin/bash
# Work around Intel I219-V (e1000e) "Detected Hardware Unit Hang" on eno1.
IFACE="${1:-eno1}"
ethtool --set-priv-flags "$IFACE" s0ix-enabled off
ethtool -K "$IFACE" tso off gso off gro off
EOF
chmod 0755 /root/disable-e1000e-s0ix.sh

# Hook runs on every ifup; skip if a post-up already references it or the old if-up.d hook exists.
if ! grep -q disable-e1000e-s0ix /etc/network/interfaces && [ ! -x /etc/network/if-up.d/disable-e1000e-s0ix ]; then
  cp /etc/network/interfaces "/etc/network/interfaces.bak-$(date +%s)"
  sed -i "s|^iface ${IFACE} inet manual\$|&\n\tpost-up /root/disable-e1000e-s0ix.sh ${IFACE}|" /etc/network/interfaces
  grep -q disable-e1000e-s0ix /etc/network/interfaces || { echo "failed to add post-up hook" >&2; exit 1; }
fi
/root/disable-e1000e-s0ix.sh "${IFACE}"

cat > /usr/local/sbin/netwatch.sh <<'EOF'
#!/bin/bash
# Reboot the host if the gateway stays unreachable (e1000e hang recovery).
GW="$(ip -4 route show default | awk '{print $3; exit}')"
STATE=/run/netwatch.fails
[ -z "$GW" ] && GW=10.20.0.1
if ping -c1 -W2 "$GW" >/dev/null 2>&1 || ping -c1 -W2 "$GW" >/dev/null 2>&1; then
  rm -f "$STATE"
  exit 0
fi
n=$(( $(cat "$STATE" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$STATE"
logger -t netwatch "gateway $GW unreachable ($n/3)"
if [ "$n" -ge 3 ]; then
  logger -t netwatch "rebooting"
  systemctl reboot --force
fi
EOF
chmod 0755 /usr/local/sbin/netwatch.sh

cat > /etc/systemd/system/netwatch.service <<'EOF'
[Unit]
Description=Reboot if gateway unreachable

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/netwatch.sh
EOF

cat > /etc/systemd/system/netwatch.timer <<'EOF'
[Unit]
Description=Gateway reachability watchdog

[Timer]
OnBootSec=10min
OnUnitActiveSec=1min

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now netwatch.timer >/dev/null
echo "$(hostname): $(ethtool --show-priv-flags "${IFACE}" | grep s0ix)," \
  "$(ethtool -k "${IFACE}" | grep '^tcp-segmentation-offload')," \
  "netwatch=$(systemctl is-active netwatch.timer)"
REMOTE
done
