#!/bin/bash
# Ejecuta un respaldo pgBackRest solo si este nodo es el primario actual.
# Se instala en los 3 nodos; cron lo invoca en todos y solo el líder respalda.
#   repo1 (Tarea 3): respaldo + expiración automática.
#   repo2 (Tarea 4, pg-backups): respaldo SIN expiración automática, porque la cuenta svc-pgbackrest
#         no tiene permiso de borrado; la expiración la hace el contenedor pg-expira con otra cuenta.
# Uso: respaldo-si-primario.sh full|diff|incr
set -euo pipefail
TIPO="${1:-diff}"

if ! curl -sf -o /dev/null http://127.0.0.1:8008/primary; then
  echo "$(date -Is) nodo no primario: se omite respaldo $TIPO"
  exit 0
fi

set -a; . /run/pgbackrest-secretos.env; set +a
echo "$(date -Is) inicio respaldo $TIPO"
pgbackrest --stanza=logiandes --repo=1 --type="$TIPO" backup
if [ -n "${PGBACKREST_REPO2_S3_KEY:-}" ]; then
  pgbackrest --stanza=logiandes --repo=2 --type="$TIPO" --no-expire-auto backup
fi
pgbackrest --stanza=logiandes info
echo "$(date -Is) fin respaldo $TIPO"
