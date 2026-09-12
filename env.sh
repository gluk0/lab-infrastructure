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
