#!/usr/bin/env bash
# Cambia el modo de replicación del clúster vía la configuración dinámica de Patroni.
#   async : synchronous_mode=false
#   sync  : synchronous_mode=quorum, synchronous_node_count=1  ->  ANY 1 (pg_x, pg_y)
source "$(dirname "$0")/lib.sh"
MODO="${1:?uso: cambiar-modo.sh async|sync}"

case "$MODO" in
  async) patronictl edit-config --force -s synchronous_mode=false ;;
  sync)  patronictl edit-config --force -s synchronous_mode=quorum -s synchronous_node_count=1 ;;
  *) echo "Modo inválido: $MODO" >&2; exit 1 ;;
esac

log "Esperando a que Patroni aplique el modo $MODO..."
for i in $(seq 1 60); do
  L="$(lider_actual || true)"
  if [ -n "$L" ]; then
    SSN="$(psql_nodo "$L" -d postgres -Atc "SHOW synchronous_standby_names")"
    if { [ "$MODO" = async ] && [ -z "$SSN" ]; } || { [ "$MODO" = sync ] && [[ "$SSN" == ANY* ]]; }; then
      log "synchronous_standby_names = '${SSN}'"
      patronictl list
      exit 0
    fi
  fi
  sleep 2
done
echo "Patroni no aplicó el modo $MODO en 120 s" >&2
exit 1
