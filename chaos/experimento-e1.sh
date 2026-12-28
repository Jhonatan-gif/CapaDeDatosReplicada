#!/usr/bin/env bash
# Repetición de E1 (pérdida de la mitad de los Pods de pedidos y uno del orquestador) bajo 10 pedidos/s durante 4 min.
# Se repitió porque en la corrida completa E1 coincidió con el fallo de JWKS de istiod (R-40): ver chaos/README.md.
set -uo pipefail
cd "$(dirname "$0")/.."; export MSYS_NO_PATHCONV=1
K="kubectl --context kind-logiandes -n logiandes"
OUT="chaos/resultados/e1-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$OUT"; L="$OUT/linea-de-tiempo.txt"
log(){ echo "$(date +%s) $(date '+%T') $*" | tee -a "$L"; }
bash load/ejecutar.sh caos-e1 caos-e1 60 > "$OUT/ejecutar.log" 2>&1 & CARGA=$!
sleep 90
log "E1 inicio: pedidos listos=$($K get deploy pedidos -o jsonpath='{.status.readyReplicas}')/$($K get deploy pedidos -o jsonpath='{.spec.replicas}')"
N=$($K get pods -l app=pedidos -o name | wc -l); P=$($K get pods -l app=pedidos -o name | head -n $(( N/2 > 0 ? N/2 : 1 )))
$K delete $P $($K get pods -l app=orquestador -o name | head -1) --grace-period=0 --force >> "$L" 2>&1
for i in $(seq 1 90); do
  nuevos=$($K get pods -l app=pedidos --no-headers | awk '$2=="2/2"' | wc -l); d=$($K get deploy pedidos -o jsonpath='{.spec.replicas}')
  [ "$i" -gt 3 ] && [ "$nuevos" -ge "${d:-2}" ] && break; sleep 2; done
log "E1 recuperado: Pods de pedidos 2/2 listos=$nuevos de $d tras ~$((i*2)) s"
$K get pods -l app=pedidos -o wide >> "$L" 2>&1
wait $CARGA; log "carga terminada"
