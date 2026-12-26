#!/usr/bin/env bash
# Ejecuta prueba_permisos.py en un contenedor efímero dentro de la red de mensajería.
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
EV="evidencias/paso1-permisos-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$EV"
R="$(pwd -W 2>/dev/null || pwd)"
docker run --rm --network logiandes_red_mensajeria \
  -v "$R/.secretos:/secretos:ro" -v "$R/tls/generados/ca-publica/ca.crt:/ca.crt:ro" \
  -v "$R/scripts/prueba_permisos.py:/prueba_permisos.py:ro" -v "$R/$EV:/salida" \
  --user root --entrypoint python logiandes/servicios:1.0 /prueba_permisos.py /secretos /ca.crt | tee "$EV/salida.txt"
