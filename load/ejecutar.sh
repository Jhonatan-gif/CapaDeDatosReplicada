#!/usr/bin/env bash
# Ejecuta un perfil de carga de k6 contra el borde PROPIO (Tarea 6) y registra el escalado.
#   uso: bash load/ejecutar.sh <perfil: moderada|rampa|pico|sostenida> [etiqueta] [segundos_extra]
# - k6 corre en un contenedor con IP fija 172.19.0.250 en la red «kind» (exenta del límite por IP
#   del borde) y envía sus métricas a Prometheus (remote write, etiqueta perfil=<etiqueta>).
# - Antes de empezar libera la flota de vehículos (load/nueva-jornada.sh).
# - Muestreo propio cada 10 s (load/muestreo.sh): réplicas, HPA, Pods Pending, conexiones PG.
# - Al terminar espera <segundos_extra> (por defecto 420 s) para registrar la bajada de réplicas
#   y el escalado a cero, guarda los eventos de escalado y exporta las series de Prometheus.
set -uo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
PERFIL="${1:?perfil}"; ETQ="${2:-$PERFIL}"; EXTRA="${3:-420}"
K="kubectl --context kind-logiandes"
NODO=$(docker inspect logiandes-control-plane -f '{{.NetworkSettings.Networks.kind.IPAddress}}')
R="load/resultados/${ETQ}-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$R"
echo "perfil=$PERFIL etiqueta=$ETQ nodo=$NODO" > "$R/contexto.txt"
$K -n logiandes get hpa,scaledobject -o wide >> "$R/contexto.txt" 2>&1
$K -n logiandes get deploy >> "$R/contexto.txt" 2>&1

bash load/nueva-jornada.sh | tee -a "$R/contexto.txt"
bash load/muestreo.sh "$R/muestras.tsv" & MUESTREO=$!
INICIO=$(date +%s); echo "$INICIO" > "$R/inicio.epoch"
echo "== $(date '+%T') k6 $PERFIL ($ETQ) -> $R"
docker run --rm --name k6-logiandes --network kind --ip 172.19.0.250 \
  -v "$PWD/load:/load:ro" -v "$PWD/$R:/resultados" \
  -v "$PWD/k8s/.secretos/cliente_farmasur:/secretos/cliente_farmasur:ro" \
  -v "$PWD/k8s/tls/generados/ca-publica:/ca:ro" -e SSL_CERT_FILE=/ca/ca.crt -e NODO="$NODO" -e PERFIL="$ETQ" \
  -e K6_PROMETHEUS_RW_SERVER_URL="http://$NODO:30090/api/v1/write" -e K6_PROMETHEUS_RW_PUSH_INTERVAL=5s \
  -e 'K6_PROMETHEUS_RW_TREND_STATS=p(95),p(99),avg,max' \
  grafana/k6:latest run -q --tag perfil="$ETQ" --system-tags=status,method,name,scenario,expected_response,check \
  -o experimental-prometheus-rw "/load/$PERFIL.js" > "$R/k6.log" 2>&1
FIN=$(date +%s); echo "$FIN" > "$R/fin.epoch"
echo "== $(date '+%T') k6 terminó ($(( (FIN-INICIO)/60 )) min); observando ${EXTRA}s más"
sleep "$EXTRA"
kill "$MUESTREO" 2>/dev/null; wait "$MUESTREO" 2>/dev/null
$K -n logiandes get events --sort-by=.metadata.creationTimestamp -o custom-columns='HORA:.metadata.creationTimestamp,OBJETO:.involvedObject.name,TIPO:.involvedObject.kind,RAZON:.reason,MENSAJE:.message' \
  | grep -E "HorizontalPodAutoscaler|ScaledObject|SuccessfulRescale|KEDAScale|FailedGetResourceMetric|FailedGetPodsMetric|FailedScheduling|Unhealthy|HORA" > "$R/eventos.txt" || true
docker run --rm --network kind -v "$PWD/load:/load:ro" -v "$PWD/$R:/resultados" logiandes/pruebas-seguridad:1.0 \
  python /load/exportar_prometheus.py "http://$NODO:30090" "$((INICIO-120))" "$((FIN+EXTRA))" "$ETQ" /resultados/prometheus.json
echo "== Resultados en $R"; cat "$R/k6-resumen.json" 2>/dev/null | head -20
