#!/bin/sh
# Crea el bucket de pgBackRest y un usuario de mínimo privilegio para él.
set -eu

i=0
until mc alias set local https://minio:9000 "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD" >/dev/null 2>&1; do
  i=$((i+1)); [ "$i" -gt 30 ] && { echo "MinIO no responde"; exit 1; }
  sleep 2
done

mc mb --ignore-existing local/logiandes-pgbackrest
mc admin policy create local pgbackrest-logiandes /init/politica-pgbackrest.json 2>/dev/null || true
mc admin user add local "$PGBACKREST_REPO1_S3_KEY" "$PGBACKREST_REPO1_S3_KEY_SECRET"
mc admin policy attach local pgbackrest-logiandes --user "$PGBACKREST_REPO1_S3_KEY" 2>/dev/null || true
echo "Bucket y usuario de pgBackRest listos"
