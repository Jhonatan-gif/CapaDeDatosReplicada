#!/usr/bin/env bash
# Genera las credenciales raíz de MinIO en storage/.secretos/ (fuera de Git, permisos 600).
# Las credenciales de Vault (fragmentos de desellado, token raíz, AppRole de KES) las crea
# vault-inicializar.sh; las de las cuentas de servicio, configurar-minio.sh.
source "$(dirname "$0")/lib.sh"
umask 077
mkdir -p "$SECRETOS/vault" "$SECRETOS/cuentas"
aleatorio() { head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c "$1"; }
[ -s "$SECRETOS/minio_root_user" ]     || printf 'admin-%s' "$(aleatorio 8)" > "$SECRETOS/minio_root_user"
[ -s "$SECRETOS/minio_root_password" ] || aleatorio 40 > "$SECRETOS/minio_root_password"
# Marcadores para que docker compose pueda montar los secrets antes de inicializar Vault
[ -e "$SECRETOS/kes_vault_role_id" ]   || : > "$SECRETOS/kes_vault_role_id"
[ -e "$SECRETOS/kes_vault_secret_id" ] || : > "$SECRETOS/kes_vault_secret_id"
log "Secretos listos en storage/.secretos (no versionado)"
