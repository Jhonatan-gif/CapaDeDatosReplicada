#!/usr/bin/env bash
# Demuestra el escalado a cero y el arranque en frío de los consumidores (Tarea 7, Paso 3).
#  1) Comprueba que facturación y notificaciones están en 0 réplicas (sin cola).
#  2) Lanza load/frio.js (5 pedidos por el borde) y muestrea cada segundo las réplicas listas.
#  3) Espera el cooldown y comprueba que ambos vuelven a 0.
# uso: bash scaling/pruebas/escalado-desde-cero.sh   (salida en scaling/evidencias/paso3-escalado-a-cero-<fecha>/)
set -uo pipefail
cd "$(dirname "$0")/../.."
export MSYS_NO_PATHCONV=1
K="kubectl --context kind-logiandes -n logiandes"
NODO=$(docker inspect logiandes-control-plane -f '{{.NetworkSettings.Networks.kind.IPAddress}}')
E="scaling/evidencias/paso3-escalado-a-cero-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$E"
rep() { local n; n=$($K get deploy "$1" -o jsonpath='{.status.readyReplicas}' 2>/dev/null); echo "${n:-0}"; }
for i in $(seq 1 40); do [ "$(rep facturacion)" = 0 ] && [ "$(rep notificaciones)" = 0 ] && break; echo "esperando a que facturación y notificaciones estén en 0..."; sleep 10; done
{ echo "== Estado inicial $(date '+%F %T')"; $K get scaledobject; $K get deploy facturacion notificaciones rastreo; } > "$E/01-estado-inicial.txt"
( echo -e "t_ms\thora\tfacturacion_listas\tnotificaciones_listas\tpods_facturacion"
  while true; do echo -e "$(date +%s%3N)\t$(date +%T)\t$(rep facturacion)\t$(rep notificaciones)\t$($K get pods -l app=facturacion --no-headers 2>/dev/null | awk '{printf "%s:%s:%s ",$1,$2,$3}')"; sleep 1; done ) > "$E/02-replicas-por-segundo.tsv" &
MUES=$!
docker run --rm --network kind --ip 172.19.0.250 -v "$PWD/load:/load:ro" \
  -v "$PWD/k8s/.secretos/cliente_farmasur:/secretos/cliente_farmasur:ro" -v "$PWD/k8s/tls/generados/ca-publica:/ca:ro" \
  -e SSL_CERT_FILE=/ca/ca.crt -e NODO="$NODO" grafana/k6:latest run -q /load/frio.js 2>&1 | grep -o 'LINEA {.*}' | sed 's/^LINEA //; s/\\"/"/g' > "$E/03-linea-de-tiempo-cliente.json"
sleep 5; kill $MUES
$K get events --sort-by=.lastTimestamp -o custom-columns='HORA:.lastTimestamp,OBJETO:.involvedObject.name,RAZON:.reason,MENSAJE:.message' \
  | grep -E "facturacion|notificaciones" | grep -E "KEDA|Scaled|Rescale|Started|Pulled|Created|Scheduled|Killing" | tail -40 > "$E/04-eventos.txt"
echo "== Esperando el cooldown (120 s + ventana 120 s) para comprobar la vuelta a cero..."
for i in $(seq 1 40); do sleep 10; [ "$(rep facturacion)" = 0 ] && [ "$(rep notificaciones)" = 0 ] && break; done
{ echo "== Estado final $(date '+%F %T') (tras ${i}0 s de espera)"; $K get scaledobject; $K get deploy facturacion notificaciones; } > "$E/05-vuelta-a-cero.txt"
echo "$E"
