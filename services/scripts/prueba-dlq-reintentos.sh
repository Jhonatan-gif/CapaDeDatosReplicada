#!/usr/bin/env bash
# Paso 3 · Reintentos con espera (5 s / 30 s / 2 min), DLQ, delivery-limit,
# mensajes que violan el contrato, alerta de Prometheus y compensación por
# tiempo límite de la SAGA. Dura unos 8 minutos.
set -uo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
EV="evidencias/paso3-dlq-reintentos-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$EV"
OUT="$EV/salida.txt"
ADMIN="admin-logiandes:$(cat ../messaging/.secretos/rabbit_admin)"
CA=../messaging/tls/generados/ca-publica/ca.crt
api() { curl -s --ssl-no-revoke --cacert "$CA" -u "$ADMIN" "https://localhost:15671/api/$1" "${@:2}"; }
colas() { docker exec rabbit1 rabbitmqctl list_queues -p logiandes name messages --silent | awk '$2>0' ; }
psql_() { docker exec -u postgres pg1 psql -d logiandes -c "$1"; }
log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$OUT"; }

bash scripts/reiniciar-datos.sh | tee -a "$OUT"; sleep 8
T0=$(date +%s)
log "1) Pedidos con fallo transitorio permanente (RUC-SRI-CAIDO) y con defecto de código (ERROR-NO-PREVISTO)"
curl -s -XPOST localhost:8080/pedidos -d '{"cliente":"RUC-SRI-CAIDO","zona":"CUENCA","total":55.5}' | tee -a "$OUT"; echo | tee -a "$OUT"
curl -s -XPOST localhost:8080/pedidos -d '{"cliente":"ERROR-NO-PREVISTO","zona":"QUITO","total":10}' | tee -a "$OUT"; echo | tee -a "$OUT"
log "2) Mensajes que violan el contrato publicados por un productor defectuoso"
docker run --rm --network logiandes_red_mensajeria --user root \
  -v "$(pwd -W)/scripts/publicar_veneno.py:/v.py:ro" \
  -v "$(pwd -W)/../messaging/tls/generados/ca-publica/ca.crt:/certs/rabbit-ca.crt:ro" \
  -v "$(pwd -W)/../messaging/.secretos/svc-pedidos:/run/secrets/rabbit:ro" \
  --entrypoint python logiandes/servicios:1.0 /v.py | tee -a "$OUT"
sleep 20
log "3) Colas con mensajes a los 20 s"; colas | tee -a "$OUT"
log "4) Esperando a que se agoten los reintentos (5 s + 30 s + 2 min)…"
sleep 150
log "5) Colas con mensajes a los $(( $(date +%s) - T0 )) s"; colas | tee -a "$OUT"
log "6) Registro del consumidor de facturación (reintentos y DLQ)"
docker logs --since "$(( $(date +%s) - T0 + 5 ))s" svc-facturacion 2>&1 | grep -E "transitorio|agotados|no previsto" | cut -c1-230 | tee -a "$OUT"
log "7) Cabeceras x-death de los mensajes en las DLQ (sin consumirlos)"
for q in facturacion.dlq orquestador.dlq notificaciones.dlq; do
  echo "--- $q" | tee -a "$OUT"
  api "queues/logiandes/$q/get" -X POST -H 'content-type: application/json' \
    -d '{"count":5,"ackmode":"ack_requeue_true","encoding":"auto","truncate":300}' \
  | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const m of JSON.parse(s)){const h=m.properties.headers||{};const d=(h["x-death"]||[]).map(x=>`${x.queue}:${x.reason}×${x.count}`);console.log(JSON.stringify({message_id:m.properties.message_id,tipo:m.properties.type,"x-intento":h["x-intento"],"x-delivery-count":h["x-delivery-count"],"x-ultimo-error":h["x-ultimo-error"],"x-first-death-reason":h["x-first-death-reason"],"x-death":d}))}})' | tee -a "$OUT"
done
log "8) Métrica y alerta en Prometheus"
curl -s "http://localhost:9090/api/v1/query?query=logiandes:dlq_mensajes" | tee "$EV/prometheus-metrica.json" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const r of JSON.parse(s).data.result)console.log(`logiandes:dlq_mensajes{queue="${r.metric.queue}"} = ${r.value[1]}`)})' | tee -a "$OUT"
sleep 40
curl -s "http://localhost:9090/api/v1/alerts" | tee "$EV/prometheus-alertas.json" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const a of JSON.parse(s).data.alerts)console.log(`${a.labels.alertname} ${a.labels.queue||""} estado=${a.state} desde=${a.activeAt} valor=${a.value}`)})' | tee -a "$OUT"
log "9) SAGA de los dos pedidos antes del tiempo límite"
psql_ "select s.datos->>'cliente' cliente, s.estado, s.motivo, s.compensaciones from orquestador.sagas s order by 1" | tee -a "$OUT"
log "10) Esperando el tiempo límite de la SAGA (300 s desde FACTURANDO) y el barrido…"
while [ "$(docker exec -u postgres pg1 psql -d logiandes -Atc "select count(*) from orquestador.sagas where estado not in ('CONFIRMADO','CANCELADO')")" != "0" ]; do
  sleep 10; [ $(( $(date +%s) - T0 )) -gt 600 ] && break
done
log "11) SAGA compensadas por tiempo límite (t = $(( $(date +%s) - T0 )) s)"
psql_ "select s.datos->>'cliente' cliente, s.estado, s.motivo, s.compensaciones from orquestador.sagas s order by 1" | tee -a "$OUT"
psql_ "select s.datos->>'cliente' cliente, t.desde, t.hacia, t.causa, to_char(t.en,'HH24:MI:SS') en from orquestador.saga_transiciones t join orquestador.sagas s using (saga_id) order by s.datos->>'cliente', t.id" | tee -a "$OUT"
psql_ "select p.cliente, p.estado, p.motivo from pedidos.pedidos p order by 1" | tee -a "$OUT"
log "12) Estado final de las colas"; colas | tee -a "$OUT"
echo "Evidencia en $EV"
