#!/bin/bash
# Ejecuta un respaldo pgBackRest solo si este nodo es el primario actual.
# Se instala en los 3 nodos; cron lo invoca en todos y solo el líder respalda.
# Uso: respaldo-si-primario.sh full|diff|incr
set -euo pipefail
TIPO="${1:-diff}"

if ! curl -sf -o /dev/null http://127.0.0.1:8008/primary; then
  echo "$(date -Is) nodo no primario: se omite respaldo $TIPO"
  exit 0
fi

set -a; . /run/pgbackrest-secretos.env; set +a
echo "$(date -Is) inicio respaldo $TIPO"
pgbackrest --stanza=logiandes --type="$TIPO" backup
pgbackrest --stanza=logiandes info
echo "$(date -Is) fin respaldo $TIPO"
