#!/usr/bin/env bash
# Evidencia del control de acceso (Paso 1): TLS obligatorio, SCRAM, rw/ro y aislamiento de red.
source "$(dirname "$0")/lib.sh"

DIR="evidencias/01-acceso"
mkdir -p "$DIR"
OUT="$DIR/verificacion-acceso.txt"
: > "$OUT"

prueba() {  # prueba "descripción" "resultado esperado" comando...
  local desc="$1" esperado="$2"; shift 2
  {
    echo "=== $desc  (esperado: $esperado)"
    echo "\$ $*" | sed -E 's/(PGPASSWORD=)[^ ]+/\1<oculta>/g'   # nunca imprimir contraseñas
    if "$@" 2>&1; then echo "--> resultado: CONEXIÓN ACEPTADA"; else echo "--> resultado: RECHAZADA"; fi
    echo
  } | tee -a "$OUT"
}

prueba "1. App -> HAProxy rw:5432 con TLS verify-full + SCRAM" "aceptada" \
  docker exec cliente psql -X -c "SELECT inet_server_addr() AS nodo, pg_is_in_recovery() AS replica, s.ssl, s.version, s.cipher FROM pg_stat_ssl s WHERE s.pid = pg_backend_pid()"

prueba "2. App -> HAProxy ro:5433 (debe caer en una réplica)" "aceptada, replica = t" \
  docker exec -e PGPORT=5433 cliente psql -X -c "SELECT inet_server_addr() AS nodo, pg_is_in_recovery() AS replica"

prueba "3. App sin TLS (sslmode=disable)" "rechazada por pg_hba" \
  docker exec -e PGSSLMODE=disable cliente psql -X -c "SELECT 1"

prueba "4. App con contraseña incorrecta" "rechazada (SCRAM)" \
  docker exec -e PGPASSWORD=incorrecta cliente psql -X -c "SELECT 1"

prueba "5. App -> pg1:5432 directo (pg1 no está en la red de aplicación)" "rechazada (sin ruta)" \
  docker exec -e PGHOST=10.0.21.21 -e PGCONNECT_TIMEOUT=3 cliente psql -X -c "SELECT 1"

prueba "6. Superusuario postgres a través de HAProxy" "rechazada por pg_hba" \
  docker exec -e PGUSER=postgres -e PGPASSWORD="$POSTGRES_SUPERUSER_PASSWORD" cliente psql -X -d postgres -c "SELECT 1"

prueba "7. Rol de aplicación a otra base (postgres)" "rechazada por pg_hba" \
  docker exec cliente psql -X -d postgres -c "SELECT 1"

{
  echo "=== Método de cifrado de contraseñas almacenado"
  psql_nodo "$(lider_actual)" -d postgres -c "SELECT rolname, left(rolpassword, 14) AS prefijo FROM pg_authid WHERE rolname IN ('app_logiandes','replicator','postgres')"
  echo "=== Conexiones de replicación (deben ir cifradas)"
  psql_nodo "$(lider_actual)" -d postgres -c "SELECT r.application_name, r.client_addr, r.state, r.sync_state, s.ssl, s.version FROM pg_stat_replication r JOIN pg_stat_ssl s USING (pid)"
} | tee -a "$OUT"

log "Evidencia en data/$OUT"
