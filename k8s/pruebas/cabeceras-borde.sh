#!/usr/bin/env bash
# Verifica que el borde no filtre detalles internos de la malla y que todas sus respuestas
# lleven HSTS (hallazgo 3 del plan de pruebas). SOLO contra el laboratorio propio.
#   uso: bash k8s/pruebas/cabeceras-borde.sh <directorio-de-evidencias>
set -uo pipefail
cd "$(dirname "$0")/../.."
export MSYS_NO_PATHCONV=1
EV="${1:?directorio de evidencias}"
NODO=$(docker inspect logiandes-control-plane -f '{{.NetworkSettings.Networks.kind.IPAddress}}')
IMG=logiandes/pruebas-seguridad:1.0
P() { docker run --rm --network kind -e BORDE="$NODO:30443" -v "$PWD/k8s/tls/generados/ca-publica:/ca:ro" \
        -v "$PWD/k8s/.secretos:/secretos:ro" "$IMG" "$@"; }
C() { P curl -s -i --max-time 15 --cacert /ca/ca.crt --connect-to api.logiandes.local:443:$NODO:30443 "$@"; }
SAL="$EV/42-correccion-cabeceras-internas.txt"
T=$(P python cliente_oidc.py cliente integracion-farmasur /secretos/cliente_farmasur)
ALTERADO="${T%?????}AAAAA"   # misma forma, firma inválida
URL=https://api.logiandes.local/api/pedidos
{
  echo "## A. JWT con firma alterada: el 401 lo emite el sidecar de pedidos y pasa por el borde"
  echo "\$ curl -i -H 'Authorization: Bearer <token alterado>' $URL"
  C -H "Authorization: Bearer $ALTERADO" "$URL" | tr -d '\r' | grep -v '^date:'
  echo; echo "## B. Sin token: el 401 lo emite el pre-filtro del borde"
  echo "\$ curl -i $URL"
  C "$URL" | tr -d '\r' | grep -v '^date:'
  echo; echo "## C. Token válido (control)"
  echo "\$ curl -i -H 'Authorization: Bearer <token válido>' $URL?id=<inexistente>"
  C -H "Authorization: Bearer $T" "$URL/00000000-0000-0000-0000-000000000000" | tr -d '\r' | grep -v '^date:'
  echo; echo "## Comprobaciones"
} > "$SAL"
ok=0; total=0
chk() { total=$((total+1)); if eval "$2"; then ok=$((ok+1)); echo "PASA  $1"; else echo "FALLA $1"; fi; }
A=$(sed -n '/^## A/,/^## B/p' "$SAL"); B=$(sed -n '/^## B/,/^## C/p' "$SAL"); Cc=$(sed -n '/^## C/,/^## Comprobaciones/p' "$SAL")
{
  chk "A: código 401" '[[ "$A" == *"HTTP/2 401"* ]]'
  chk "A: sin la URL interna (svc.cluster.local)" '[[ "$A" != *"svc.cluster.local"* ]]'
  chk "A: sin x-envoy-upstream-service-time" '[[ "${A,,}" != *"x-envoy-"* ]]'
  chk "A: WWW-Authenticate neutro" '[[ "$A" == *"realm=\"logiandes\", error=\"invalid_token\""* ]]'
  chk "A: con HSTS" '[[ "${A,,}" == *"strict-transport-security"* ]]'
  chk "B: código 401 con HSTS" '[[ "$B" == *"HTTP/2 401"* && "${B,,}" == *"strict-transport-security"* ]]'
  chk "C: control sin cabeceras de Envoy y con HSTS" '[[ "${Cc,,}" != *"x-envoy-"* && "${Cc,,}" == *"strict-transport-security"* ]]'
  echo "Comprobaciones que pasan: $ok de $total"
} | tee -a "$SAL"
