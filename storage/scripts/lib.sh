#!/usr/bin/env bash
# Funciones comunes de los scripts de storage/. Se ejecutan desde Git Bash o Linux.
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ALMACEN="$(pwd)"
SECRETOS="$ALMACEN/.secretos"

log() { printf '\033[1;34m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*" >&2; }

# Ejecuta en la estación del operador (mc, vault, kes, openssl, jq)
cli()  { docker exec -i almacen-cli "$@"; }
clis() { docker exec -i almacen-cli bash -c "$*"; }   # con comillas/redirecciones dentro del contenedor

# vault con el token de administración (leído DENTRO del contenedor, nunca en la línea de comandos)
vault_admin() { docker exec -i almacen-cli bash -c 'VAULT_TOKEN="$(cat /secretos/vault/token-raiz)" vault "$@"' _ "$@"; }

vault_sellado() { clis "vault status -format=json 2>/dev/null | jq -r .sealed; true"; }

esperar_minio() {
  local i
  for i in $(seq 1 60); do
    cli mc admin info logiandes >/dev/null 2>&1 && return 0
    sleep 2
  done
  echo "MinIO no respondió" >&2; return 1
}

# Guarda en evidencias/<exp>/<archivo> la salida de un comando y la muestra
EVID=""
nueva_evidencia() { EVID="evidencias/$1"; mkdir -p "$EVID"; log "Evidencias en storage/$EVID"; }
anotar() { local f="$1" rc; shift; { echo "\$ $*"; set +e; "$@" 2>&1; rc=$?; set -e; echo "[código de salida: $rc]"; } | tee -a "$EVID/$f"; }
