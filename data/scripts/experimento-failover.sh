#!/usr/bin/env bash
# Paso 3: caída abrupta del primario bajo carga y medición de RTO, RPO y p95.
#
# Uso:  scripts/experimento-failover.sh async|sync
# Variables opcionales: DURACION (s, 150) · T_CAIDA (s tras iniciar la carga, 40) · TASA (escr/s, 50)
#
# Método reproducible:
#   1. Se fija el modo de replicación en Patroni.
#   2. El generador (en la red de aplicación) escribe a TASA escr/s contra HAProxy rw.
#   3. En T_CAIDA se mata el contenedor del primario con SIGKILL (equivale a apagar la VM:
#      mueren postmaster y Patroni sin cierre ordenado).
#   4. Se registra el instante de la caída en el reloj del cliente (mismo reloj del generador).
#   5. Al terminar la carga se calculan RTO/RPO/p95 contra el nuevo primario.
#   6. Se reincorpora el antiguo primario y se registra si Patroni usó pg_rewind.
source "$(dirname "$0")/lib.sh"

MODO="${1:?uso: experimento-failover.sh async|sync}"
DURACION="${DURACION:-150}"
T_CAIDA="${T_CAIDA:-40}"
TASA="${TASA:-50}"
EXP="failover-${MODO}-$(date +%Y%m%d-%H%M%S)"
DIR="evidencias/$EXP"
mkdir -p "$DIR"

log "== Experimento $EXP (duración ${DURACION}s, caída en t=${T_CAIDA}s, ${TASA} escr/s)"
scripts/cambiar-modo.sh "$MODO" | tee "$DIR/modo.txt"

# Todos los nodos deben estar sanos antes de empezar
for n in "${NODOS[@]}"; do corriendo "$n" || docker start "$n" >/dev/null; done
for i in $(seq 1 90); do
  [ "$(patronictl list | grep -cE '\| (running|streaming) ')" -ge 3 ] && break; sleep 2
done

ANTIGUO="$(esperar_lider)"
patronictl list | tee "$DIR/01-patronictl-antes.txt"
psql_nodo "$ANTIGUO" -d postgres -c "SELECT application_name, client_addr, state, sync_state, replay_lag FROM pg_stat_replication" \
  | tee "$DIR/01-replicacion-antes.txt"

log "Vaciando prueba_failover"
docker exec cliente psql -X -q -c "TRUNCATE prueba_failover"

log "Iniciando generador de carga"
docker exec -d cliente python /trabajo/scripts/carga/generador_carga.py \
  --salida "/trabajo/$DIR" --duracion "$DURACION" --tasa "$TASA"

sleep "$T_CAIDA"

log "kill -9 del primario $ANTIGUO"
T0="$(t_cliente)"
docker kill --signal=SIGKILL "$ANTIGUO" >/dev/null
T1="$(t_cliente)"
log "Primario muerto (t_caida=$T0)"

log "Esperando nuevo líder (el bloqueo del antiguo expira tras ttl)..."
NUEVO=""
for i in $(seq 1 180); do
  NUEVO="$(lider_actual || true)"
  [ -n "$NUEVO" ] && [ "$NUEVO" != "$ANTIGUO" ] && break
  sleep 1
done
[ -n "$NUEVO" ] && [ "$NUEVO" != "$ANTIGUO" ] || { echo "No se eligió nuevo líder" >&2; exit 1; }
log "Nuevo primario: $NUEVO"
patronictl list | tee "$DIR/02-patronictl-tras-failover.txt"

cat > "$DIR/eventos.json" <<EOF
{
  "modo": "$MODO",
  "primario_antiguo": "$ANTIGUO",
  "primario_nuevo": "$NUEVO",
  "t_caida": $T0,
  "t_caida_confirmada": $T1,
  "metodo_caida": "docker kill --signal=SIGKILL (equivale a apagado abrupto de la VM)"
}
EOF

log "Esperando a que termine el generador..."
until [ -f "$DIR/fin.json" ]; do sleep 2; done

log "Analizando RTO/RPO/p95"
docker exec cliente python /trabajo/scripts/carga/analizar_failover.py --dir "/trabajo/$DIR"

log "Reincorporando el antiguo primario $ANTIGUO"
DESDE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
docker start "$ANTIGUO" >/dev/null
for i in $(seq 1 90); do
  ESTADO="$(patronictl list | awk -F'|' -v n="$ANTIGUO" '{m=$2; gsub(/ /,"",m)} m==n {gsub(/^ +| +$/,"",$5); print $5}')"
  [ "$ESTADO" = "streaming" ] && break
  sleep 2
done
patronictl list | tee "$DIR/03-patronictl-reincorporado.txt"
docker logs --since "$DESDE" "$ANTIGUO" > "$DIR/03-log-reincorporacion-$ANTIGUO.txt" 2>&1 || true
{
  echo "Estado final de $ANTIGUO: ${ESTADO:-desconocido}"
  echo "Líneas relevantes del log de Patroni:"
  grep -Ei 'rewind|demot|follow|replica|bootstrap|timeline|basebackup' "$DIR/03-log-reincorporacion-$ANTIGUO.txt" || echo "(sin coincidencias)"
} | tee "$DIR/03-reincorporacion-resumen.txt"

log "Experimento terminado. Evidencias en data/$DIR (resumen.md, figura_failover.png)"
