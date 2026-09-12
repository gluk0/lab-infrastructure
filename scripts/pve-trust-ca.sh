#!/usr/bin/env bash
set -euo pipefail

HOST="${1:-root@10.20.0.10}"
DEST_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/lab"
DEST="${DEST_DIR}/pve-root-ca.pem"

mkdir -p "${DEST_DIR}"
ssh "${HOST}" cat /etc/pve/pve-root-ca.pem > "${DEST}"
chmod 0644 "${DEST}"
