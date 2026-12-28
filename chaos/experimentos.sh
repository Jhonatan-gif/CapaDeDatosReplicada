#!/usr/bin/env bash
# Experimentos de resiliencia del Proyecto Final (Componente 4), bajo carga moderada (load/caos.js, 10 pedidos/s, 13 min).
#   E1 (t=120 s)  caída de capacidad de aplicación: se eliminan a la fuerza la mitad de los Pods de pedidos y uno del orquestador
#                 (el laboratorio tiene un solo nodo de Kubernetes: no se puede drenar sin perder todo; ver informe).
#   E2 (t=270 s)  caída del primario de PostgreSQL: SIGKILL al contenedor del líder de Patroni; se reincorpora a los 120 s.
#   E3 (t=480 s)  caída de un consumidor: facturación pausada en 0 réplicas (KEDA paused-replicas) durante 90 s.
# Hipótesis (definidas antes): ver chaos/README.md. Resultado en load/resultados/caos-*/ y chaos/resultados/.
set -uo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
K="kubectl --context kind-logiandes -n logiandes"
OUT="chaos/resultados/$(date +%Y%m%d-%H%M%S)"; mkdir -p "$OUT"; L="$OUT/linea-de-tiempo.txt"
log(){ echo "$(date +%s) $(date '+%T') $*" | tee -a "$L"; }
lider(){ for n in pg1 pg2 pg3; do docker exec "$n" sh -c 'curl -s http://localhost:8008/patroni' 2>/dev/null | grep -q '"role": *"primary"' && { echo "$n"; return; }; done; echo ninguno; }
bash load/ejecutar.sh caos caos 240 > "$OUT/ejecutar.log" 2>&1 & CARGA=$!
sleep 120
log "E1 inicio: réplicas pedidos=$($K get deploy pedidos -o jsonpath='{.status.readyReplicas}')"
P=$($K get pods -l app=pedidos -o name | head -n $(( $($K get pods -l app=pedidos -o name | wc -l) / 2 > 0 ? $($K get pods -l app=pedidos -o name | wc -l) / 2 : 1 )))
$K delete $P $($K get pods -l app=orquestador -o name | head -1) --grace-period=0 --force >> "$L" 2>&1
for i in $(seq 1 60); do r=$($K get deploy pedidos -o jsonpath='{.status.readyReplicas}'); d=$($K get deploy pedidos -o jsonpath='{.spec.replicas}'); [ "${r:-0}" -ge "${d:-2}" ] && break; sleep 2; done
log "E1 recuperado: pedidos listos=${r:-0}/${d:-?}"
sleep $(( 270 - 120 - 2*i > 0 ? 270 - 120 - 2*i : 1 ))
VIEJO=$(lider); log "E2 inicio: primario=$VIEJO -> docker kill -s KILL"
docker kill -s KILL "$VIEJO" >> "$L" 2>&1
for i in $(seq 1 120); do N=$(lider); [ "$N" != ninguno ] && [ "$N" != "$VIEJO" ] && break; sleep 1; done
log "E2 nuevo primario=$N"
docker exec -u postgres "$N" psql -h /var/run/postgresql -Atc "select now()" >/dev/null 2>&1 && log "E2 escritura posible en $N"
sleep 120; docker start "$VIEJO" >> "$L" 2>&1; log "E2 $VIEJO reiniciado (se reincorpora como réplica)"
sleep $(( 480 - 270 - 120 - i > 0 ? 480 - 270 - 120 - i : 1 ))
log "E3 inicio: facturación pausada en 0"; $K annotate scaledobject facturacion autoscaling.keda.sh/paused-replicas=0 --overwrite >> "$L" 2>&1
for t in 0 30 60 90; do sleep 30; log "E3 réplicas facturación=$($K get deploy facturacion -o jsonpath='{.status.replicas}')"; done
$K annotate scaledobject facturacion autoscaling.keda.sh/paused-replicas- >> "$L" 2>&1; log "E3 facturación reanudada"
wait $CARGA; log "carga terminada"
docker exec -u postgres pg1 patronictl -c /etc/patroni.yml list >> "$L" 2>&1 || true
