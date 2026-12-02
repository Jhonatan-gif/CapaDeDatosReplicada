#!/usr/bin/env bash
# Captura el estado del clúster y del repositorio de respaldos (evidencia para el informe).
source "$(dirname "$0")/lib.sh"
DIR="evidencias/estado-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$DIR"
L="$(esperar_lider)"
{
  echo "## patronictl list";            patronictl list
  echo; echo "## patronictl topology";  patronictl topology
  echo; echo "## pg_stat_replication (líder $L)"
  psql_nodo "$L" -d postgres -c "SELECT application_name, client_addr, state, sync_state, sync_priority, write_lag, flush_lag, replay_lag FROM pg_stat_replication"
  echo "## synchronous_standby_names"
  psql_nodo "$L" -d postgres -Atc "SHOW synchronous_standby_names"
  echo; echo "## pg_stat_archiver"
  psql_nodo "$L" -d postgres -c "SELECT archived_count, last_archived_wal, last_archived_time, failed_count FROM pg_stat_archiver"
  echo "## pgbackrest info"
  docker exec -u postgres "$L" pgbackrest --stanza=logiandes info
} 2>&1 | tee "$DIR/estado.txt"
log "Evidencia en data/$DIR/estado.txt"
