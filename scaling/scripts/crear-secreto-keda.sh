#!/usr/bin/env bash
# Crea/actualiza el Secret «keda-rabbitmq» (namespace logiandes) que usa la TriggerAuthentication.
# La contraseña se lee de messaging/.secretos/svc-keda (fuera de Git) y nunca se imprime.
set -euo pipefail
cd "$(dirname "$0")/../.."
K="kubectl --context kind-logiandes"
PWD_KEDA=$(tr -d '\r\n' < messaging/.secretos/svc-keda)
$K -n logiandes create secret generic keda-rabbitmq \
  --from-literal=host="https://svc-keda:${PWD_KEDA}@10.0.13.11:15671/logiandes" \
  --from-literal=tls=enable \
  --from-file=ca=messaging/tls/generados/ca.crt \
  --dry-run=client -o yaml | $K apply -f - >/dev/null
echo "Secret keda-rabbitmq aplicado (claves: $($K -n logiandes get secret keda-rabbitmq -o jsonpath='{.data}' | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(Object.keys(JSON.parse(s)).join(", ")))'))"
