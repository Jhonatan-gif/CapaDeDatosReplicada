#!/usr/bin/env bash
# Paso 4 · Entrega a la capa de datos (data/.env, NO versionado) las credenciales de repo2:
#   svc-pgbackrest        -> PGBACKREST_REPO2_S3_KEY / _S3_KEY_SECRET (nodos PostgreSQL, sin borrado)
#   svc-pgbackrest-expira -> PGBACKREST_REPO2_EXPIRA_S3_KEY / _SECRET (solo contenedor pg-expira)
#   PGBACKREST_REPO2_CIPHER_PASS: clave de cifrado del repositorio pgBackRest (capa de cliente)
# No imprime ningún valor.
source "$(dirname "$0")/lib.sh"
ENV="$ALMACEN/../data/.env"
[ -f "$ENV" ] || { echo "Falta data/.env (ejecuta data/scripts/generar-secretos.sh)" >&2; exit 1; }
poner() { grep -q "^$1=" "$ENV" && sed -i "s#^$1=.*#$1=$2#" "$ENV" || printf '%s=%s\n' "$1" "$2" >> "$ENV"; }
poner PGBACKREST_REPO2_S3_KEY svc-pgbackrest
poner PGBACKREST_REPO2_S3_KEY_SECRET "$(cat "$SECRETOS/cuentas/svc-pgbackrest")"
poner PGBACKREST_REPO2_EXPIRA_S3_KEY svc-pgbackrest-expira
poner PGBACKREST_REPO2_EXPIRA_S3_KEY_SECRET "$(cat "$SECRETOS/cuentas/svc-pgbackrest-expira")"
grep -q '^PGBACKREST_REPO2_CIPHER_PASS=' "$ENV" || \
  printf 'PGBACKREST_REPO2_CIPHER_PASS=%s\n' "$(head -c 64 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 48)" >> "$ENV"
log "data/.env actualizado con las variables de repo2: $(grep -c '^PGBACKREST_REPO2_' "$ENV") variables"
