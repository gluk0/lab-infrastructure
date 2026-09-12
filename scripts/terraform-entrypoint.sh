#!/usr/bin/env bash
set -euo pipefail

if [[ -n "${CUSTOM_CA_CERT_FILE:-}" ]]; then
  if [[ ! -r "${CUSTOM_CA_CERT_FILE}" ]]; then
    echo "CUSTOM_CA_CERT_FILE is not readable: ${CUSTOM_CA_CERT_FILE}" >&2
    exit 1
  fi

  ca_bundle="$(mktemp)"
  trap 'rm -f "${ca_bundle}"' EXIT
  cat "${SSL_CERT_FILE}" "${CUSTOM_CA_CERT_FILE}" >"${ca_bundle}"

  export SSL_CERT_FILE="${ca_bundle}"
  export NIX_SSL_CERT_FILE="${ca_bundle}"
  export CURL_CA_BUNDLE="${ca_bundle}"
  export GIT_SSL_CAINFO="${ca_bundle}"
fi

if [[ "$#" -eq 0 ]]; then
  set -- terraform --help
else
  case "$1" in
    terraform | bash | sh | nix | git | jq | ssh | scp | curl | env | /*)
      ;;
    *)
      set -- terraform "$@"
      ;;
  esac
fi

exec "$@"
