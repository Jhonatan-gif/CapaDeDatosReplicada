#!/usr/bin/env bash
# Instala la plataforma de métricas y escalado de la Tarea 7 en el clúster kind «logiandes»:
# metrics-server, Prometheus (+ kube-state-metrics y node-exporter), Grafana, Prometheus
# Adapter y KEDA. Versiones fijadas. Idempotente (helm upgrade --install).
#   uso: HELM=/ruta/helm bash scaling/scripts/instalar-plataforma.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
export MSYS_NO_PATHCONV=1
HELM="${HELM:-helm}"
K="kubectl --context kind-logiandes"
H="$HELM --kube-context kind-logiandes"
V=scaling/plataforma

$HELM repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/ >/dev/null 2>&1 || true
$HELM repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null 2>&1 || true
$HELM repo add grafana https://grafana.github.io/helm-charts >/dev/null 2>&1 || true
$HELM repo add kedacore https://kedacore.github.io/charts >/dev/null 2>&1 || true
$HELM repo update >/dev/null

for ns in monitoreo keda; do
  $K create namespace "$ns" --dry-run=client -o yaml | $K apply -f - >/dev/null
  $K label ns "$ns" istio-injection=disabled --overwrite >/dev/null   # fuera de la malla
done

# Secretos (archivos en scaling/.secretos/, ignorados por Git)
mkdir -p scaling/.secretos
[ -s scaling/.secretos/grafana_admin ] || openssl rand -hex 16 | tr -d '\r\n' > scaling/.secretos/grafana_admin
$K -n monitoreo create secret generic grafana-admin --from-literal=usuario=admin \
  --from-file=clave=scaling/.secretos/grafana_admin --dry-run=client -o yaml | $K apply -f - >/dev/null
$K -n monitoreo create secret generic ca-rabbitmq --from-file=ca.crt=messaging/tls/generados/ca.crt \
  --dry-run=client -o yaml | $K apply -f - >/dev/null
$K -n monitoreo create configmap grafana-tablero-escalado --from-file=scaling/dashboards/ \
  --dry-run=client -o yaml | $K apply -f - >/dev/null

$H upgrade --install metrics-server metrics-server/metrics-server --version 3.14.0 -n kube-system -f $V/metrics-server.yaml --wait --timeout 5m
$H upgrade --install prometheus prometheus-community/prometheus --version 31.3.3 -n monitoreo -f $V/prometheus.yaml --wait --timeout 10m
$H upgrade --install prometheus-adapter prometheus-community/prometheus-adapter --version 5.5.0 -n monitoreo -f $V/prometheus-adapter.yaml --wait --timeout 5m
$H upgrade --install grafana grafana/grafana --version 10.5.15 -n monitoreo -f $V/grafana.yaml --wait --timeout 5m
$H upgrade --install keda kedacore/keda --version 2.21.2 -n keda -f $V/keda.yaml --wait --timeout 10m

echo "== APIs de métricas registradas"
$K get apiservice | grep -E "metrics.k8s.io" || true
