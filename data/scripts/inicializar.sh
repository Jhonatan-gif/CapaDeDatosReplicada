#!/usr/bin/env bash
# Paso 1 y 2: espera el clúster, crea rol/BD/esquema de la aplicación, crea la stanza
# de pgBackRest, ejecuta el respaldo completo inicial y guarda evidencias.
source "$(dirname "$0")/lib.sh"

DIR="evidencias/00-inicial"
mkdir -p "$DIR"

log "Esperando líder de Patroni..."
LIDER="$(esperar_lider 120)"
log "Líder: $LIDER"

log "Esperando a que las 3 instancias estén en ejecución..."
for i in $(seq 1 120); do
  n=$(patronictl list | grep -cE '\| (running|streaming) ' || true)
  [ "$n" -ge 3 ] && break
  sleep 2
done
patronictl list | tee "$DIR/patronictl-list.txt"

log "Creando rol app_logiandes, base de datos logiandes y esquema"
psql_nodo "$LIDER" -d postgres -v pass="$APP_PASSWORD" <<'SQL'
SELECT format('CREATE ROLE app_logiandes LOGIN PASSWORD %L', :'pass')
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_logiandes') \gexec
SELECT format('ALTER ROLE app_logiandes PASSWORD %L', :'pass') \gexec
SELECT 'CREATE DATABASE logiandes OWNER app_logiandes'
 WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'logiandes') \gexec
REVOKE CONNECT ON DATABASE logiandes FROM PUBLIC;
GRANT CONNECT ON DATABASE logiandes TO app_logiandes;
SQL
psql_nodo "$LIDER" -d logiandes < sql/esquema.sql

log "pgBackRest: stanza-create + check"
docker exec -u postgres "$LIDER" pgbackrest --stanza=logiandes stanza-create | tee "$DIR/pgbackrest-stanza-create.txt"
docker exec -u postgres "$LIDER" pgbackrest --stanza=logiandes check        | tee "$DIR/pgbackrest-check.txt"

log "Respaldo completo inicial"
docker exec -u postgres "$LIDER" pgbackrest --stanza=logiandes --type=full backup | tee "$DIR/pgbackrest-backup-full.txt"
docker exec -u postgres "$LIDER" pgbackrest --stanza=logiandes info | tee "$DIR/pgbackrest-info.txt"

log "Configuración efectiva relevante"
{
  echo "## patronictl show-config"; patronictl show-config
  echo; echo "## pg_hba_file_rules"
  psql_nodo "$LIDER" -d postgres -c "SELECT line_number, type, database, user_name, address, netmask, auth_method FROM pg_hba_file_rules ORDER BY line_number"
  echo "## parámetros"
  psql_nodo "$LIDER" -d postgres -c "SELECT name, setting FROM pg_settings WHERE name IN ('ssl','ssl_min_protocol_version','password_encryption','archive_mode','archive_command','archive_timeout','synchronous_commit','synchronous_standby_names','wal_level','data_checksums','wal_log_hints') ORDER BY name"
  echo "## cron de respaldos"; docker exec "$LIDER" cat /etc/cron.d/pgbackrest
} | tee "$DIR/configuracion.txt"

log "Listo. Evidencias en data/$DIR"
