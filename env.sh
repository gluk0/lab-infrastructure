#!/bin/sh
# Usage: source ./env.sh   (from any directory inside the repo)

# When sourced, $0 is the shell, not this file; use BASH_SOURCE / zsh's %x instead.
_ENV_SH="${BASH_SOURCE[0]:-${(%):-%x}}"
[ -n "$_ENV_SH" ] || _ENV_SH="$0"
ENV_FILE="$(cd "$(dirname "$_ENV_SH")" 2>/dev/null && pwd)/.env"
unset _ENV_SH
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
