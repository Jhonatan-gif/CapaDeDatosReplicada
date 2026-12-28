#!/usr/bin/env bash
# make test: pedido extremo a extremo con token válido y verificación en la base de datos (factura y notificación).
set -uo pipefail
cd "$(dirname "$0")/.."; export MSYS_NO_PATHCONV=1
NODO=$(docker inspect logiandes-control-plane -f '{{.NetworkSettings.Networks.kind.IPAddress}}')
OUT="chaos/resultados/humo-$(date +%Y%m%d-%H%M%S).txt"; mkdir -p chaos/resultados
docker run --rm --network kind -v "$PWD/load:/load:ro" -v "$PWD/k8s/.secretos/cliente_farmasur:/secretos/cliente_farmasur:ro" \
  -v "$PWD/k8s/tls/generados/ca-publica:/ca:ro" -e SSL_CERT_FILE=/ca/ca.crt -e NODO="$NODO" grafana/k6:latest run -q /load/humo.js 2>&1 \
  | grep -oE '(HUMO|TOKEN).*' | sed 's/\\"/"/g' | tee "$OUT"
ID=$(grep -o 'pedido_id=[0-9a-f-]*' "$OUT" | cut -d= -f2)
L=$(for n in pg1 pg2 pg3; do docker exec "$n" sh -c 'curl -s http://localhost:8008/patroni' 2>/dev/null | grep -q '"role": *"primary"' && echo $n; done)
[ -n "$ID" ] && docker exec -u postgres "$L" psql -h /var/run/postgresql -d logiandes -c "
  select 'saga' as que, estado::text, actualizada_en::text from orquestador.sagas where pedido_id='$ID'
  union all select 'factura', estado, emitida_en::text from facturacion.facturas where pedido_id='$ID'
  union all select 'notificacion', count(*)::text, max(enviada_en)::text from notificaciones.notificaciones where pedido_id='$ID'
  union all select 'seguimiento', count(*)::text, max(creado_en)::text from rastreo.seguimientos where pedido_id='$ID';" | tee -a "$OUT"
grep -q 'RESULTADO OK' "$OUT"
