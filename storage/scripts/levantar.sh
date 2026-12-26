#!/usr/bin/env bash
# Arranque completo y ordenado del almacenamiento (idempotente). Orden obligatorio:
#   1. secretos y certificados  2. Vault  3. inicializar o DESELLAR Vault  4. KES  5. MinIO
#   6. buckets/claves/cuentas   7. credenciales de repo2 para pgBackRest
# KES termina si Vault está sellado al arrancar (el login AppRole devuelve 503), y MinIO no puede
# cifrar ni descifrar sin KES: por eso KES y MinIO se levantan solo después del desellado.
# Requisito previo: la capa de datos (data/) creó las redes red_datos, red_app y red_restauracion.
source "$(dirname "$0")/lib.sh"
for r in logiandes_red_datos logiandes_red_app logiandes_red_restauracion; do
  docker network inspect "$r" >/dev/null 2>&1 || { echo "Falta la red $r: levanta primero data/ (docker compose up -d)" >&2; exit 1; }
done

bash scripts/generar-secretos.sh
bash scripts/generar-certs.sh
docker compose build -q
docker compose up -d vault cli
for i in $(seq 1 30); do rc=0; cli vault status >/dev/null 2>&1 || rc=$?; [ "$rc" -ne 1 ] && break; sleep 1; done   # 0 = abierto, 2 = sellado

if [ -s "$SECRETOS/kes_vault_secret_id" ]; then
  bash scripts/vault-desellar.sh "$@"
else
  bash scripts/vault-inicializar.sh
fi

docker compose up -d kes
sleep 3
cli kes key ls | grep -q clave-minio-sistema || cli kes key create clave-minio-sistema
docker compose up -d minio1 minio2 minio3 minio4
bash scripts/configurar-minio.sh
bash scripts/conectar-pgbackrest.sh
log "Almacenamiento listo: $(cli mc admin info logiandes --json | cli jq -r '[.info.servers[].state] | map(select(.=="online")) | length') de 4 nodos en línea"
