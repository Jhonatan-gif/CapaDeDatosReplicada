#!/usr/bin/env bash
# Verifica que la auditoría de ModSecurity (partes AHZ) NO registre Authorization ni cookies,
# pero siga registrando la URI y las reglas. SOLO contra el laboratorio propio.
#   uso: bash k8s/pruebas/auditoria-sin-cabeceras.sh <directorio-de-evidencias>
set -uo pipefail
cd "$(dirname "$0")/../.."
export MSYS_NO_PATHCONV=1
EV="${1:?directorio de evidencias}"; SAL="$EV/43-auditoria-sin-cabeceras.txt"
K="kubectl --context kind-logiandes"
NODO=$(docker inspect logiandes-control-plane -f '{{.NetworkSettings.Networks.kind.IPAddress}}')
P() { docker run --rm -i --network kind -e BORDE="$NODO:30443" -v "$PWD/k8s/tls/generados/ca-publica:/ca:ro" \
        -v "$PWD/k8s/.secretos:/secretos:ro" logiandes/pruebas-seguridad:1.0 "$@"; }
T=$(P python cliente_oidc.py cliente integracion-farmasur /secretos/cliente_farmasur)
MARCA="cookie-de-prueba-$RANDOM"
{
  echo "## SQLi con token válido y una cookie marcada ($MARCA)"
  echo "Partes de auditoría: $($K -n borde get deploy borde -o jsonpath='{.spec.template.spec.containers[?(@.name=="nginx")].env[?(@.name=="MODSEC_AUDIT_LOG_PARTS")].value}')"
  printf 'Respuesta: '
  P curl -s -o /dev/null -w "%{http_code}\n" --cacert /ca/ca.crt --connect-to api.logiandes.local:443:$NODO:30443 \
    -H "Authorization: Bearer $T" -H "Cookie: KC_RESTART=$MARCA" "https://api.logiandes.local/api/pedidos?id=1'%20OR%20'1'='1"
  sleep 3
  REG=$($K -n borde logs deploy/borde -c nginx --since=1m | grep '"transaction"' | tail -1)
  echo "### Transacción de auditoría (resumen)"
  echo "$REG" | P python -c 'import json,sys; t=json.loads(sys.stdin.read())["transaction"]; r=t.get("request",{}); print("uri:", r.get("uri")); print("cabeceras registradas:", list((r.get("headers") or {}).keys())); print("reglas:", ",".join(m["details"]["ruleId"] for m in t.get("messages",[])))'
  echo "### Comprobaciones"
  if [[ "$REG" == *"eyJ"* ]]; then echo "FALLA el token aparece en la auditoría"; else echo "PASA  el token NO aparece en la auditoría"; fi
  if [[ "$REG" == *"$MARCA"* ]]; then echo "FALLA la cookie aparece en la auditoría"; else echo "PASA  la cookie NO aparece en la auditoría"; fi
  if [[ "$REG" == *"942100"* ]]; then echo "PASA  la regla 942100 sigue registrada"; else echo "FALLA no se registró la regla"; fi
} | tee "$SAL"
