#!/usr/bin/env bash
# Ejecuta tls/generar-certs.sh dentro de un contenedor con openssl.
set -euo pipefail
cd "$(dirname "$0")/.."
MSYS_NO_PATHCONV=1 docker run --rm -v "$(pwd -W 2>/dev/null || pwd)/tls:/tls" alpine:3.20 \
  sh -c "apk add --no-cache openssl >/dev/null && sh /tls/generar-certs.sh /tls/generados"
