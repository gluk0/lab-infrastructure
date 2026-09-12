#!/bin/sh
# Usage: source ./env.sh   (from any directory inside the repo)

ENV_FILE="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/.env"
[ -f "$ENV_FILE" ] || ENV_FILE="./.env"

if [ ! -f "$ENV_FILE" ]; then
  echo "env.sh: $ENV_FILE not found (copy .env.example)" >&2
  return 1 2>/dev/null || exit 1
fi

set -a
# shellcheck disable=SC1090
. "$ENV_FILE"
set +a

# Terraform / the bpg-proxmox provider are Go programs: they only read extra CAs
LAB_CA_BUNDLE="${LAB_CA_BUNDLE:-${XDG_CONFIG_HOME:-$HOME/.config}/lab/ca-bundle.pem}"
if [ -f "$LAB_CA_BUNDLE" ]; then
  export SSL_CERT_FILE="$LAB_CA_BUNDLE"
else
  echo "env.sh: $LAB_CA_BUNDLE not found" >&2
fi
