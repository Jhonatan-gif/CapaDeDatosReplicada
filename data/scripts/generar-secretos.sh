#!/usr/bin/env bash
# Crea data/.env con secretos aleatorios (NO se versiona: está en .gitignore).
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -f .env ]; then
  echo "data/.env ya existe; no se sobrescribe."
  exit 0
fi

r() { openssl rand -hex "$1"; }
umask 077
cat > .env <<EOF
POSTGRES_SUPERUSER_PASSWORD=$(r 24)
REPLICATION_PASSWORD=$(r 24)
APP_PASSWORD=$(r 24)
MINIO_ROOT_USER=minioadmin-$(r 4)
MINIO_ROOT_PASSWORD=$(r 24)
PGBACKREST_REPO1_S3_KEY=pgbackrest-$(r 6)
PGBACKREST_REPO1_S3_KEY_SECRET=$(r 24)
PGBACKREST_REPO1_CIPHER_PASS=$(r 32)
EOF
echo "data/.env creado. Guarda PGBACKREST_REPO1_CIPHER_PASS en un gestor de secretos:"
echo "sin ella los respaldos cifrados NO se pueden restaurar."
