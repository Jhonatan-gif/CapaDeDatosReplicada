#!/usr/bin/env bash
# Prepara PostgreSQL (Tarea 3) para la Tarea 6:
#   - base y rol de Keycloak (contraseña de k8s/.secretos/keycloak_bd por stdin)
#   - columnas nuevas de pedidos (services/sql/20-tarea6.sql)
# La regla de pg_hba de Keycloak está en data/patroni/patroni.yml (se aplica con
# «patronictl edit-config»/reload, ver más abajo).
set -euo pipefail
cd "$(dirname "$0")/../.."
export MSYS_NO_PATHCONV=1
LIDER=$(for n in pg1 pg2 pg3; do
  docker exec "$n" curl -s -o /dev/null -w "%{http_code} $n\n" http://localhost:8008/primary 2>/dev/null
done | awk '$1==200{print $2}')
echo "Primario: $LIDER"
{ echo "\\set pw '$(cat k8s/.secretos/keycloak_bd)'"; cat k8s/sql/keycloak.sql; } \
  | docker exec -i -u postgres "$LIDER" psql -d postgres -q -v ON_ERROR_STOP=1
docker exec -i -u postgres "$LIDER" psql -d logiandes -q -v ON_ERROR_STOP=1 < services/sql/20-tarea6.sql
# pg_hba: el fichero patroni.yml de cada nodo ya trae la regla; se recarga la configuración
docker exec "$LIDER" patronictl -c /etc/patroni/patroni.yml reload pg-pedidos --force >/dev/null
sleep 3
docker exec -u postgres "$LIDER" psql -d postgres -Atc \
  "select line_number, type, database, user_name, address from pg_hba_file_rules where 'keycloak' = any(database)"
