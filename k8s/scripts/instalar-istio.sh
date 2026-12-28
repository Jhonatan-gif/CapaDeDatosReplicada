#!/usr/bin/env bash
# Instala Istio con la configuración de k8s/cluster/istio.yaml y la CA del laboratorio
# como raíz adicional del resolvedor de JWKS (Keycloak sirve el JWKS con esa CA).
set -euo pipefail
cd "$(dirname "$0")/.."
ISTIOCTL="${ISTIOCTL:-istioctl}"
CA=tls/generados/ca-publica/ca.crt
TMP=$(mktemp)
{ echo "apiVersion: install.istio.io/v1alpha1"; echo "kind: IstioOperator"; echo "spec:"
  echo "  values:"; echo "    pilot:"; echo "      jwksResolverExtraRootCA: |"
  tr -d '\r' < "$CA" | sed 's/^/        /'; } > "$TMP"
"$ISTIOCTL" install --context kind-logiandes -y -f cluster/istio.yaml -f "$TMP"
rm -f "$TMP"
