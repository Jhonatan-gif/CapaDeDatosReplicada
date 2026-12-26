#!/usr/bin/env bash
# Paso 5 · Validación de no pérdida de mensajes bajo carga con fallas.
#   Carga: 50 pedidos/s durante 300 s (15 000 pedidos)
#   t =  60 s  se detiene en seco el consumidor de facturación (SIGKILL)
#   t = 135 s  se vuelve a iniciar (75 s fuera de servicio)
#   t = 180 s  se detiene en seco el nodo rabbit2 del clúster (SIGKILL)
#   t = 245 s  se vuelve a iniciar y se reincorpora (65 s fuera)
# Después espera a que todo drene (incluidas las SAGA que vencen por tiempo
# límite) y ejecuta scripts/verificar.sql.
set -uo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
TASA=${TASA:-50}; DURACION=${DURACION:-300}
NOMBRE="paso5-carga-fallas-$(date +%Y%m%d-%H%M%S)"
EV="evidencias/$NOMBRE"; mkdir -p "$EV"
OUT="$EV/cronologia.txt"
log() { echo "[$(date +%H:%M:%S)] t=$(( $(date +%s) - T0 ))s $*" | tee -a "$OUT"; }
pend() { docker exec -u postgres pg1 psql -d logiandes -Atc "$1" 2>/dev/null; }

bash scripts/reiniciar-datos.sh | tee "$EV/reinicio.txt"
sleep 10
T0=$(date +%s); echo "$T0" > "$EV/t0.txt"
log "inicio de la carga: $TASA pedidos/s durante $DURACION s"
docker compose run --rm carga --tasa "$TASA" --duracion "$DURACION" --salida "/evidencias/$NOMBRE/carga.json" \
  > "$EV/carga.txt" 2>&1 &
PID_CARGA=$!

# Muestreo de colas cada 5 s (independiente del nodo que se cae)
(
  echo "t_s,cola,listos,sin_confirmar,consumidores" > "$EV/colas.csv"
  while kill -0 $PID_CARGA 2>/dev/null || [ ! -f "$EV/fin_muestreo" ]; do
    t=$(( $(date +%s) - T0 ))
    for n in rabbit1 rabbit3; do
      r=$(docker exec $n rabbitmqctl list_queues -p logiandes name messages_ready messages_unacknowledged consumers --silent 2>/dev/null) && break
    done
    echo "$r" | awk -v t=$t 'NF==4{print t","$1","$2","$3","$4}' >> "$EV/colas.csv"
    sleep 5
  done
) &
PID_MUESTREO=$!

espera_hasta() { while [ $(( $(date +%s) - T0 )) -lt "$1" ]; do sleep 1; done; }
espera_hasta 60;  log "FALLA (a): docker stop -t 0 svc-facturacion"; docker stop -t 0 svc-facturacion >/dev/null
espera_hasta 135; log "RECUPERACIÓN (a): docker start svc-facturacion"; docker start svc-facturacion >/dev/null
espera_hasta 180; log "FALLA (b): docker stop -t 0 rabbit2 (SIGKILL al nodo)"; docker stop -t 0 rabbit2 >/dev/null
sleep 5; log "clúster sin rabbit2:"; docker exec rabbit1 rabbitmqctl cluster_status --formatter json 2>/dev/null | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log("  en ejecución: "+j.running_nodes.join(", "))})' | tee -a "$OUT"
espera_hasta 245; log "RECUPERACIÓN (b): docker start rabbit2"; docker start rabbit2 >/dev/null
wait $PID_CARGA
log "fin de la carga"; tail -16 "$EV/carga.txt" | tee -a "$OUT"
sleep 20
docker exec rabbit1 rabbitmqctl cluster_status --formatter json 2>/dev/null | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log("  nodos en ejecución tras reincorporar rabbit2: "+j.running_nodes.join(", "))})' | tee -a "$OUT"

log "esperando a que drenen outbox, colas y SAGA (máx. 12 min)"
while :; do
  p=$(pend "select (select count(*) from pedidos.outbox where enviado_en is null)+(select count(*) from orquestador.outbox where enviado_en is null)+(select count(*) from rastreo.outbox where enviado_en is null)+(select count(*) from facturacion.outbox where enviado_en is null)")
  s=$(pend "select count(*) from orquestador.sagas where estado not in ('CONFIRMADO','CANCELADO')")
  q=$(docker exec rabbit1 rabbitmqctl list_queues -p logiandes name messages --silent 2>/dev/null | awk '$1!~/\.dlq$/{s+=$2}END{print s+0}')
  echo "  t=$(( $(date +%s) - T0 ))s outbox_pendiente=$p sagas_no_finales=$s mensajes_en_colas(no DLQ)=$q" >> "$OUT"
  [ "$p" = "0" ] && [ "$s" = "0" ] && [ "$q" = "0" ] && break
  [ $(( $(date +%s) - T0 )) -gt $(( DURACION + 720 )) ] && { log "AVISO: no drenó en el tiempo máximo"; break; }
  sleep 10
done
log "drenado: outbox_pendiente=$p sagas_no_finales=$s mensajes_en_colas=$q"
touch "$EV/fin_muestreo"; sleep 6; kill $PID_MUESTREO 2>/dev/null

log "verificación"
docker exec -i -u postgres pg1 psql -d logiandes < scripts/verificar.sql > "$EV/verificacion.txt" 2>&1
cat "$EV/verificacion.txt" >> "$OUT"
docker exec rabbit1 rabbitmqctl list_queues -p logiandes name type messages members --silent > "$EV/colas-final.txt" 2>&1
grep -E "dlq" "$EV/colas-final.txt" | tee -a "$OUT"
bash scripts/dlq-resumen.sh facturacion.dlq | tee -a "$OUT"
# Registros relevantes de los servicios durante la prueba
for c in svc-pedidos logiandes-servicios-orquestador-1 logiandes-servicios-orquestador-2 svc-rastreo svc-facturacion svc-notificaciones; do
  docker logs --since "$(( $(date +%s) - T0 + 30 ))s" "$c" 2>&1 \
    | grep -E "interrumpido|conectado|agotados|DLQ|barrido|no previsto" | cut -c1-220 > "$EV/log-$c.txt"
  echo "$c: reconexiones=$(grep -c 'conectado a RabbitMQ' "$EV/log-$c.txt") interrupciones=$(grep -c interrumpido "$EV/log-$c.txt")" | tee -a "$OUT"
done
docker logs --since "$(( $(date +%s) - T0 + 30 ))s" rabbit2 2>&1 | grep -iE "startup complete|leader|joined|recover|ra: " | head -40 > "$EV/log-rabbit2.txt"
# Serie de Prometheus (mensajes por cola) para la figura
FIN=$(date +%s)
curl -s "http://localhost:9090/api/v1/query_range?query=max%20by%20(queue)%20(rabbitmq_detailed_queue_messages)&start=$T0&end=$FIN&step=5" > "$EV/prometheus-colas.json"
curl -s "http://localhost:9090/api/v1/alerts" > "$EV/prometheus-alertas.json"
log "evidencia en $EV"
