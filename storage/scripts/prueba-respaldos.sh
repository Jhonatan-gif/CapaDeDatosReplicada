#!/usr/bin/env bash
# Paso 4 · Respaldos de la Tarea 3 en el bucket pg-backups (repo2) e integridad.
#  1. Datos de control en el primario (huella: conteo + md5 ordenado).
#  2. stanza-create/check en repo2 y respaldo COMPLETO con la cuenta svc-pgbackrest (sin borrado).
#  3. pgbackrest verify sobre repo2.
#  4. Las dos capas de cifrado vistas desde el bucket (cuenta de auditoría).
#  5. Retención: con 3 completos, expire con la cuenta de respaldo falla (no puede borrar) y
#     con la cuenta de expiración (contenedor pg-expira) elimina el más antiguo.
#  6. Restauración de prueba desde repo2 en la red aislada (pg-restore) y comparación de la huella.
# Requiere: capa de datos y almacenamiento levantados, y conectar-pgbackrest.sh ejecutado.
source "$(dirname "$0")/lib.sh"
DATA="$ALMACEN/../data"
nueva_evidencia "paso4-respaldos-$(date +%Y%m%d-%H%M%S)"
PGDATA_R=/var/lib/postgresql/data/pgdata
HUELLA="SELECT count(*) || ' | ' || md5(coalesce(string_agg(id || ':' || cliente || ':' || estado || ':' || total, ',' ORDER BY id), '')) FROM pedidos"

L="$(docker exec pg1 patronictl -c /etc/patroni/patroni.yml list 2>/dev/null | awk -F'|' '$4 ~ /Leader/ { gsub(/ /, "", $2); print $2 }')"
[ -n "$L" ] || { echo "No hay líder en el clúster de datos" >&2; exit 1; }
pgb() { docker exec -u postgres "$L" pgbackrest --stanza=logiandes "$@"; }
psql_l() { docker exec -i -u postgres "$L" psql -X -v ON_ERROR_STOP=1 -d logiandes "$@"; }
log "Líder: $L"

log "1. Datos de control"
psql_l -q <<'SQL'
TRUNCATE pedidos RESTART IDENTITY;
INSERT INTO pedidos (cliente, estado, total)
SELECT 'cliente-' || (g % 500), (ARRAY['pendiente','enviado','entregado','cancelado'])[1 + g % 4],
       round((random() * 500)::numeric, 2)
FROM generate_series(1, 100000) g;
SQL
HUELLA_OK="$(psql_l -Atc "$HUELLA")"
echo "Huella en el primario $L: $HUELLA_OK" | tee "$EVID/01-huella-origen.txt"

log "2. stanza-create, check y respaldo completo en repo2"
anotar 02-respaldo-repo2.txt docker exec -u postgres "$L" grep -E '^repo2-' /etc/pgbackrest/pgbackrest.conf
for i in 1 2 3 4 5; do pgb stanza-create >/dev/null 2>&1 && break; sleep 5; done   # reintenta si el archivado asíncrono tiene el bloqueo
anotar 02-respaldo-repo2.txt pgb stanza-create
anotar 02-respaldo-repo2.txt pgb check
INI=$(date +%s.%N)
anotar 02-respaldo-repo2.txt pgb --repo=2 --type=full --no-expire-auto backup
FIN=$(date +%s.%N)
DUR_BACKUP="$(awk -v a="$INI" -v b="$FIN" 'BEGIN{printf "%.1f", b-a}')"
anotar 02-respaldo-repo2.txt pgb --repo=2 info

log "3. pgbackrest verify"
anotar 03-verify.txt pgb --repo=2 --verbose verify

log "4. Dos capas de cifrado vistas desde el bucket (cuenta auditoria, solo lectura)"
anotar 04-dos-capas.txt cli mc ls -r auditoria/pg-backups/pg-pedidos/backup/
anotar 04-dos-capas.txt cli mc stat auditoria/pg-backups/pg-pedidos/backup/logiandes/backup.info
anotar 04-dos-capas.txt clis "mc cat auditoria/pg-backups/pg-pedidos/backup/logiandes/backup.info | head -c 48 | od -c | head -3"
anotar 04-dos-capas.txt clis "mc cat auditoria/pg-backups/pg-pedidos/backup/logiandes/backup.info | grep -a -c 'backup-label' ; true"
anotar 04-dos-capas.txt cli mc encrypt info logiandes/pg-backups

log "5. Retención con cuentas separadas: dos completos más (3 en total)"
for i in 2 3; do pgb --repo=2 --type=full --no-expire-auto backup >/dev/null; done
anotar 05-retencion.txt pgb --repo=2 info
anotar 05-retencion.txt pgb --repo=2 expire
anotar 05-retencion.txt pgb --repo=2 info
anotar 05-retencion.txt bash -c "cd '$DATA' && docker compose --profile expira run --rm pg-expira 2>&1 | grep -vE '^ (Container|Network)' "
anotar 05-retencion.txt pgb --repo=2 info
anotar 05-retencion.txt clis "mc ls -r --versions auditoria/pg-backups/pg-pedidos/backup/ | awk '{print \$NF, \$(NF-1)}' | sort | uniq -c | sort -rn | head -5; echo; echo 'marcadores de borrado (DEL):'; mc ls -r --versions auditoria/pg-backups/ | grep -c ' DEL '"

# Ninguna cuenta de pgBackRest puede borrar VERSIONES (borrado permanente): lo expirado queda como
# versión no actual y la regla ILM lo purga a los 7 días (ventana para recuperar un expire indebido).
V_INFO="$(cli mc ls --versions --json logiandes/pg-backups/pg-pedidos/backup/logiandes/backup.info | cli jq -rs 'min_by(.versionOrdinal).versionId')"
anotar 05-retencion.txt cli mc rm --version-id "$V_INFO" svc-pgbackrest-expira/pg-backups/pg-pedidos/backup/logiandes/backup.info
anotar 05-retencion.txt cli mc rm --version-id "$V_INFO" svc-pgbackrest/pg-backups/pg-pedidos/backup/logiandes/backup.info

log "6. Restauración de prueba desde repo2 en la red aislada"
( cd "$DATA" && docker compose --profile pitr up -d --force-recreate pg-restore >/dev/null 2>&1 )
sleep 3
docker exec -u postgres pg-restore bash -c "pg_ctl -D $PGDATA_R stop -m immediate >/dev/null 2>&1 || true; rm -rf $PGDATA_R; mkdir -p -m 0700 $PGDATA_R"
anotar 06-restauracion.txt docker exec pg-restore getent hosts s3.logiandes.local
INI=$(date +%s.%N)
anotar 06-restauracion.txt docker exec -u postgres pg-restore pgbackrest --stanza=logiandes --repo=2 \
  --archive-mode=off --log-level-console=info restore
docker exec -u postgres pg-restore pg_ctl -D "$PGDATA_R" -w -t 1800 -l /tmp/pg-restore.log start \
  -o "-c listen_addresses=localhost -c archive_mode=off -c synchronous_standby_names='' -c primary_conninfo=''" >/dev/null
until [ "$(docker exec -u postgres pg-restore psql -X -At -d postgres -c 'SELECT pg_is_in_recovery()' 2>/dev/null)" = "f" ]; do sleep 0.5; done
FIN=$(date +%s.%N)
DUR_RESTORE="$(awk -v a="$INI" -v b="$FIN" 'BEGIN{printf "%.1f", b-a}')"
HUELLA_REST="$(docker exec -u postgres pg-restore psql -X -At -d logiandes -c "$HUELLA")"
anotar 06-restauracion.txt docker exec -u postgres pg-restore psql -X -d logiandes -c "SELECT estado, count(*), sum(total) FROM pedidos GROUP BY estado ORDER BY estado"
COINCIDE=false; [ "$HUELLA_REST" = "$HUELLA_OK" ] && COINCIDE=true

cat > "$EVID/resultados.json" <<EOF
{
  "lider": "$L",
  "huella_origen": "$HUELLA_OK",
  "huella_restaurada_desde_repo2": "$HUELLA_REST",
  "datos_coinciden": $COINCIDE,
  "duracion_respaldo_completo_s": $DUR_BACKUP,
  "duracion_restauracion_hasta_promocion_s": $DUR_RESTORE
}
EOF
cat "$EVID/resultados.json"
docker exec -u postgres pg-restore pg_ctl -D "$PGDATA_R" stop -m fast >/dev/null 2>&1 || true
