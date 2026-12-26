#!/usr/bin/env bash
# Resume el contenido de una DLQ sin consumirla: mensajes, message_id distintos y causas.
set -euo pipefail
cd "$(dirname "$0")/.."
Q=${1:-facturacion.dlq}
curl -s --ssl-no-revoke --cacert ../messaging/tls/generados/ca-publica/ca.crt \
  -u "admin-logiandes:$(cat ../messaging/.secretos/rabbit_admin)" \
  "https://localhost:15671/api/queues/logiandes/$Q/get" -X POST -H 'content-type: application/json' \
  -d '{"count":1000,"ackmode":"ack_requeue_true","encoding":"auto","truncate":50}' \
| node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const m=JSON.parse(s);const c={},r={};
  m.forEach(x=>{c[x.properties.message_id]=(c[x.properties.message_id]||0)+1;const k=(x.properties.headers||{})["x-first-death-reason"];r[k]=(r[k]||0)+1});
  console.log(`'"$Q"': mensajes=${m.length} message_id_distintos=${Object.keys(c).length} copias_repetidas=${m.length-Object.keys(c).length} causas=${JSON.stringify(r)}`)})'
