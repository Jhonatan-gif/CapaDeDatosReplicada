#!/bin/sh
# Prepara el entorno de KES sin escribir secretos en archivos de configuración:
# - credenciales AppRole de Vault: Docker secrets (/run/secrets), nunca variables del compose;
# - identidades mTLS: se calculan del certificado público de cada cliente.
# Corre como root solo para leer /run/secrets; el servidor se ejecuta como el usuario "kes".
set -eu
KES_VAULT_ROLE_ID="$(cat /run/secrets/kes_vault_role_id)"
KES_VAULT_SECRET_ID="$(cat /run/secrets/kes_vault_secret_id)"
KES_MINIO_IDENTITY="$(kes identity of /certs/cliente-minio.crt)"
KES_ADMIN_IDENTITY="$(kes identity of /certs/cliente-admin.crt)"
export KES_VAULT_ROLE_ID KES_VAULT_SECRET_ID KES_MINIO_IDENTITY KES_ADMIN_IDENTITY
exec su-exec kes kes server --config /etc/kes/config.yml "$@"
