#!/usr/bin/env bash
# Genera los secretos de la mensajería en messaging/.secretos/ (ignorado por Git).
# No sobrescribe los existentes.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .secretos
gen() { [ -s ".secretos/$1" ] || openssl rand -hex "$2" | tr -d '\r\n' > ".secretos/$1"; }
gen erlang_cookie 32
gen rabbit_admin 24
for u in svc-pedidos svc-orquestador svc-rastreo svc-facturacion svc-notificaciones svc-monitoreo svc-keda; do
  gen "$u" 24
done
chmod 600 .secretos/* 2>/dev/null || true
echo "Secretos en messaging/.secretos/: $(ls .secretos | tr '\n' ' ')"
