#!/usr/bin/env bash
# Paso 4: borrado accidental controlado + restauración PITR en un entorno aislado.
#
# 1. Carga FILAS pedidos y calcula una huella de control (conteo + md5 ordenado).
# 2. Registra T_OBJETIVO (hora de la BD), espera y ejecuta el "error":
#      DELETE FROM pedidos;   -- se quería: DELETE FROM pedidos WHERE estado = 'cancelado';
# 3. Fuerza el archivado del WAL (pgbackrest check) para que el error quede en el repositorio.
# 4. En pg-restore (red aislada 10.0.29.0/24, solo ve MinIO, fuera de etcd/Patroni):
#      pgbackrest restore --type=time --target=T_OBJETIVO --target-action=promote
#    y arranca PostgreSQL hasta que sale de recuperación. Se cronometra todo.
# 5. Verifica con consultas de control que la huella coincide con el estado previo al error.
source "$(dirname "$0")/lib.sh"

FILAS="${FILAS:-50000}"
EXP="pitr-$(date +%Y%m%d-%H%M%S)"
DIR="evidencias/$EXP"
mkdir -p "$DIR"
PGDATA_R=/var/lib/postgresql/data/pgdata
HUELLA="SELECT count(*) || ' | ' || md5(coalesce(string_agg(id || ':' || cliente || ':' || estado || ':' || total, ',' ORDER BY id), '')) FROM pedidos"

LIDER="$(esperar_lider)"
log "== $EXP (líder $LIDER, $FILAS pedidos)"

docker exec -u postgres "$LIDER" pgbackrest --stanza=logiandes info | tee "$DIR/00-pgbackrest-info-antes.txt"
grep -q "full backup" "$DIR/00-pgbackrest-info-antes.txt" || { echo "No hay respaldo completo: ejecuta scripts/inicializar.sh" >&2; exit 1; }

log "Cargando datos de negocio"
psql_nodo "$LIDER" -d logiandes -q <<SQL
TRUNCATE pedidos RESTART IDENTITY;
INSERT INTO pedidos (cliente, estado, total)
SELECT 'cliente-' || (g % 500),
       (ARRAY['pendiente','enviado','entregado','cancelado'])[1 + g % 4],
       round((random() * 500)::numeric, 2)
FROM generate_series(1, $FILAS) g;
SQL

HUELLA_OK="$(psql_nodo "$LIDER" -d logiandes -Atc "$HUELLA")"
CANCELADOS="$(psql_nodo "$LIDER" -d logiandes -Atc "SELECT count(*) FROM pedidos WHERE estado='cancelado'")"
sleep 1
T_OBJ="$(psql_nodo "$LIDER" -d logiandes -Atc "SELECT clock_timestamp()")"
log "Estado correcto: $HUELLA_OK  ·  T_OBJETIVO = $T_OBJ"
sleep 3

T_ERR="$(psql_nodo "$LIDER" -d logiandes -Atc "SELECT clock_timestamp()")"
log "ERROR CONTROLADO a las $T_ERR: DELETE FROM pedidos (faltó WHERE estado='cancelado')"
BORRADAS="$(psql_nodo "$LIDER" -d logiandes -Atc "WITH d AS (DELETE FROM pedidos RETURNING 1) SELECT count(*) FROM d")"
HUELLA_ERR="$(psql_nodo "$LIDER" -d logiandes -Atc "$HUELLA")"
log "Filas borradas: $BORRADAS (debieron ser $CANCELADOS). Estado tras el error: $HUELLA_ERR"

log "Forzando archivado del WAL (pgbackrest check)"
docker exec -u postgres "$LIDER" pgbackrest --stanza=logiandes check | tee "$DIR/01-check-archivado.txt"

log "Preparando entorno aislado pg-restore"
docker compose --profile pitr up -d pg-restore >/dev/null
docker exec -u postgres pg-restore bash -c "pg_ctl -D $PGDATA_R stop -m immediate >/dev/null 2>&1 || true; rm -rf $PGDATA_R; mkdir -p -m 0700 $PGDATA_R"

# ---------------------------------------------------------------- cronómetro
INI="$(date +%s.%N)"
log "pgbackrest restore --type=time --target='$T_OBJ'"
docker exec -u postgres pg-restore pgbackrest --stanza=logiandes \
  --type=time "--target=$T_OBJ" --target-action=promote --archive-mode=off \
  --log-level-console=info restore 2>&1 | tee "$DIR/02-restore.log"
FIN_COPIA="$(date +%s.%N)"

docker exec -u postgres pg-restore pg_ctl -D "$PGDATA_R" -w -t 1800 -l /tmp/pg-restore.log start \
  -o "-c listen_addresses=localhost -c archive_mode=off -c synchronous_standby_names='' -c primary_conninfo=''" >/dev/null
until [ "$(docker exec -u postgres pg-restore psql -X -At -d postgres -c 'SELECT pg_is_in_recovery()' 2>/dev/null)" = "f" ]; do
  sleep 0.5
done
FIN="$(date +%s.%N)"
# ---------------------------------------------------------------------------

docker exec pg-restore cat /tmp/pg-restore.log > "$DIR/03-postgres-recuperacion.log" 2>&1 || true
HUELLA_REST="$(docker exec -u postgres pg-restore psql -X -At -d logiandes -c "$HUELLA")"
{
  echo "## Consultas de control en la instancia restaurada"
  docker exec -u postgres pg-restore psql -X -d logiandes -c "SELECT estado, count(*), sum(total) FROM pedidos GROUP BY estado ORDER BY estado"
  docker exec -u postgres pg-restore psql -X -d logiandes -c "SELECT (SELECT max(creado) FROM pedidos) AS ultimo_pedido, pg_last_xact_replay_timestamp() AS ultima_tx_reproducida, (SELECT timeline_id FROM pg_control_checkpoint()) AS timeline"
} | tee "$DIR/04-consultas-control.txt"

COINCIDE=false; [ "$HUELLA_REST" = "$HUELLA_OK" ] && COINCIDE=true
VENTANA="$(psql_nodo "$LIDER" -d postgres -Atc "SELECT round(extract(epoch FROM '$T_ERR'::timestamptz - '$T_OBJ'::timestamptz)::numeric, 3)")"
FILAS_ESPERADAS="${HUELLA_OK%% |*}"
FILAS_REST="${HUELLA_REST%% |*}"
RTO_TOTAL="$(awk -v a="$INI" -v b="$FIN" 'BEGIN{printf "%.1f", b-a}')"
RTO_COPIA="$(awk -v a="$INI" -v b="$FIN_COPIA" 'BEGIN{printf "%.1f", b-a}')"
RTO_REPLAY="$(awk -v a="$FIN_COPIA" -v b="$FIN" 'BEGIN{printf "%.1f", b-a}')"

cat > "$DIR/resultados.json" <<EOF
{
  "experimento": "$EXP",
  "filas_cargadas": $FILAS,
  "t_objetivo": "$T_OBJ",
  "t_error": "$T_ERR",
  "filas_borradas_por_error": $BORRADAS,
  "filas_que_debian_borrarse": $CANCELADOS,
  "huella_antes_del_error": "$HUELLA_OK",
  "huella_despues_del_error": "$HUELLA_ERR",
  "huella_restaurada": "$HUELLA_REST",
  "datos_coinciden": $COINCIDE,
  "rto_restauracion_s": $RTO_TOTAL,
  "rto_fase_restore_s": $RTO_COPIA,
  "rto_fase_replay_y_promocion_s": $RTO_REPLAY,
  "rpo_ventana_s": $VENTANA,
  "transacciones_perdidas": $(( FILAS_ESPERADAS - FILAS_REST ))
}
EOF
cat "$DIR/resultados.json"
docker exec -u postgres "$LIDER" pgbackrest --stanza=logiandes info > "$DIR/05-pgbackrest-info-despues.txt"

log "Coinciden: $COINCIDE · tiempo total de restauración: ${RTO_TOTAL}s · evidencias en data/$DIR"
log "Nota: el clúster productivo sigue con el DELETE aplicado; para reparar se copiarían"
log "las filas desde pg-restore (no se sobrescribe el primario)."
