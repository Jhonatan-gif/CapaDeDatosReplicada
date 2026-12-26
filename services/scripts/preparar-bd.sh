#!/usr/bin/env bash
# Crea roles, esquemas y tablas de los servicios en el primario actual de Patroni.
# Las contraseñas se generan en services/.secretos/ (ignorado por Git) y viajan a
# psql por stdin, nunca como argumentos visibles.
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
mkdir -p .secretos
for s in pedidos orquestador rastreo facturacion notificaciones; do
  [ -s ".secretos/bd_$s" ] || openssl rand -hex 24 | tr -d '\r\n' > ".secretos/bd_$s"
done
LIDER=$(for n in pg1 pg2 pg3; do
  docker exec "$n" curl -s -o /dev/null -w "%{http_code} $n\n" http://localhost:8008/primary 2>/dev/null
done | awk '$1==200{print $2}')
echo "Primario: $LIDER"
{
  for s in pedidos orquestador rastreo facturacion notificaciones; do
    echo "\\set pw_$s '$(cat .secretos/bd_$s)'"
  done
  cat sql/00-roles.sql sql/10-tablas.sql
} | docker exec -i -u postgres "$LIDER" psql -d logiandes -q -v ON_ERROR_STOP=1
docker exec -u postgres "$LIDER" psql -d logiandes -Atc \
  "select n.nspname, count(c.*) from pg_namespace n join pg_class c on c.relnamespace=n.oid and c.relkind='r'
   where n.nspname in ('pedidos','orquestador','rastreo','facturacion','notificaciones') group by 1 order by 1"
