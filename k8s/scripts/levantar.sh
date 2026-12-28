#!/usr/bin/env bash
# Levanta TODO lo de la Tarea 6 desde cero (requiere data/ y messaging/ en marcha y
# services/scripts/preparar-bd.sh ejecutado). Idempotente en lo posible.
#   uso: ISTIOCTL=/ruta/istioctl bash k8s/scripts/levantar.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
export MSYS_NO_PATHCONV=1
K="kubectl --context kind-logiandes"

# 1. Secretos locales, CA y certificados (no se sobrescriben)
bash k8s/scripts/generar-secretos.sh
[ -f k8s/tls/generados/ca.key ] || docker run --rm -u 0 -v "$PWD/k8s/tls:/tls" --entrypoint sh owasp/modsecurity-crs:nginx /tls/generar-certs.sh /tls/generados

# 2. Base de Keycloak y columnas nuevas de pedidos (PostgreSQL de la T3)
bash k8s/scripts/preparar-bd.sh

# 3. Clúster kind conectado a las redes de datos y mensajería
kind get clusters | grep -qx logiandes || kind create cluster --config k8s/cluster/kind-logiandes.yaml
docker network connect --ip 10.0.11.60 logiandes_red_app logiandes-control-plane 2>/dev/null || true
docker network connect --ip 10.0.13.60 logiandes_red_mensajeria logiandes-control-plane 2>/dev/null || true

# 4. Imágenes (docker save de una sola plataforma: kind load falla con imágenes multiplataforma)
(cd services && docker build -q -t logiandes/servicios:1.1 .)
(cd k8s/pruebas && docker build -q -t logiandes/pruebas-seguridad:1.0 .)
TMP=$(mktemp -d)
for i in logiandes/servicios:1.1 owasp/modsecurity-crs:nginx quay.io/keycloak/keycloak:26.4 curlimages/curl:latest; do
  docker save --platform linux/amd64 -o "$TMP/img.tar" "$i" && kind load image-archive "$TMP/img.tar" --name logiandes
done

# 5. Istio, namespaces, secretos y manifiestos
bash k8s/scripts/instalar-istio.sh
$K apply -f k8s/base/namespaces.yaml
$K label ns default istio-injection=disabled --overwrite
bash k8s/scripts/crear-secretos-k8s.sh
$K -n borde get cm waf-modo >/dev/null 2>&1 || $K -n borde create configmap waf-modo --from-literal=MODSEC_RULE_ENGINE=On
$K apply -f k8s/identidad/keycloak.yaml
$K -n identidad rollout status deploy/keycloak --timeout=600s
$K apply -f k8s/seguridad/ -f k8s/base/egreso.yaml -f k8s/base/servicios.yaml -f k8s/borde/borde.yaml -f k8s/pruebas/sin-malla.yaml
$K -n logiandes rollout status deploy --timeout=300s
$K -n borde rollout status deploy/borde --timeout=300s
# 6. Si istiod arrancó antes que Keycloak (p. ej. tras reiniciar el nodo), guardó un JWKS sin claves
#    válidas y rechaza todos los JWT hasta el próximo refresco: se reinicia para que lo vuelva a leer.
if $K -n istio-system logs deploy/istiod --since=30m 2>/dev/null | grep -q "JWKS fetch failed"; then
  echo "istiod no pudo leer el JWKS de Keycloak: se reinicia"
  $K -n istio-system rollout restart deploy/istiod
  $K -n istio-system rollout status deploy/istiod --timeout=300s
fi
echo "Listo. Borde en https://api.logiandes.local y https://auth.logiandes.local (127.0.0.1:443)."
