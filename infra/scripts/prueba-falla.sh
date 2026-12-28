#!/usr/bin/env bash
# Prueba de falla (Paso 5): monitor activo, destrucción de un nodo, 3+ minutos
# de observación, reincorporación con `tofu apply` y registro de marcas de tiempo.
# Uso (desde la raíz del repo): ./infra/scripts/prueba-falla.sh [nodo]
set -euo pipefail
DIR="infra/envs/dev"
EVID="evidencias/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$EVID"
export LB="$(tofu -chdir="$DIR" output -raw lb_direccion)"
NODO="${1:-$(tofu -chdir="$DIR" output -json nodos_app | python3 -c 'import json,sys; print(sorted(json.load(sys.stdin))[0])')}"
marca() { echo "# EVENTO $(date +%T.%3N) $*" | tee -a "$EVID/evidencia-failover.log"; }

echo "Nodo objetivo: $NODO  ·  LB: $LB  ·  evidencias en $EVID"
./infra/scripts/monitor.sh "$EVID/evidencia-failover.log" > /dev/null &
MON=$!
trap 'kill $MON 2>/dev/null || true' EXIT

sleep 30;  marca "linea-base-ok"
marca "destroy-inicio $NODO"
tofu -chdir="$DIR" destroy -auto-approve -target="module.compute.aws_instance.app[\"$NODO\"]" | tee "$EVID/destroy-target.txt"
marca "destroy-fin $NODO"
sleep 180; marca "fin-observacion-3min"
marca "apply-inicio"
tofu -chdir="$DIR" apply -auto-approve | tee "$EVID/apply-reincorporacion.txt"
marca "apply-fin"
# Esperar a que el nodo vuelva a atender (cloud-init + rise del health check), máx. 10 min.
for _ in $(seq 1 600); do
  if tail -n 5 "$EVID/evidencia-failover.log" | grep -q "$NODO"; then marca "nodo-reincorporado $NODO"; break; fi
  sleep 1
done
sleep 30
kill $MON
python3 infra/scripts/analizar-failover.py "$EVID/evidencia-failover.log" "$NODO" | tee "$EVID/resumen.txt"
