#!/usr/bin/env bash
# Fetch the Proxmox cluster root CA so the provider can run with insecure=false.
# Usage: scripts/pve-trust-ca.sh [root@10.20.0.10]
set -euo pipefail

HOST="${1:-root@10.20.0.10}"
DEST_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/lab"
DEST="${DEST_DIR}/pve-root-ca.pem"

mkdir -p "${DEST_DIR}"
ssh "${HOST}" cat /etc/pve/pve-root-ca.pem > "${DEST}"
chmod 0644 "${DEST}"

echo "wrote ${DEST}"
echo
echo "Either install it system-wide:"
echo "  sudo cp ${DEST} /usr/local/share/ca-certificates/pve-root-ca.crt && sudo update-ca-certificates"
echo "or point Go's TLS stack at it for terraform only (add to .env):"
echo "  SSL_CERT_FILE=${DEST}"
echo
echo "Note: SSL_CERT_FILE replaces the system bundle for terraform; providers that talk to"
echo "public HTTPS (registry, Image Factory) will then fail unless the file also contains"
echo "the system CAs. Prefer the system-wide install, or concatenate:"
echo "  cat /etc/ssl/certs/ca-certificates.crt ${DEST} > ${DEST_DIR}/ca-bundle.pem"
