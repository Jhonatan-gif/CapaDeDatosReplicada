#!/usr/bin/env bash
# Inicializa Vault UNA sola vez y lo deja listo para KES.
#  1. operator init: 5 fragmentos Shamir, umbral 3. Cada fragmento se guarda en un archivo
#     separado (en producción: uno por custodio, cifrado con su PGP y fuera de línea).
#  2. Desella con 3 fragmentos.
#  3. Auditoría a archivo, KV v1 "kv", Transit "transit" con la clave de envoltura "kes-envoltura".
#  4. Política y AppRole de KES (role_id / secret_id a .secretos -> Docker secrets).
source "$(dirname "$0")/lib.sh"
umask 077

if [ -s "$SECRETOS/kes_vault_secret_id" ]; then
  log "Vault ya está inicializado; nada que hacer"; exit 0
fi

if [ "$(clis "vault status -format=json 2>/dev/null | jq -r .initialized; true")" != "true" ]; then
  log "vault operator init (5 fragmentos, umbral 3)"
  clis 'vault operator init -key-shares=5 -key-threshold=3 -format=json > /tmp/init.json
      for i in 0 1 2 3 4; do jq -r ".unseal_keys_b64[$i]" /tmp/init.json > /secretos/vault/custodio-$((i+1)).fragmento; done
      jq -r .root_token /tmp/init.json > /secretos/vault/token-raiz
      chmod 600 /secretos/vault/*; shred -u /tmp/init.json 2>/dev/null || rm -f /tmp/init.json'
fi

"$(dirname "$0")/vault-desellar.sh"

log "Auditoría, motores KV v1 y Transit, clave de envoltura"
vault_admin audit enable file file_path=/vault/logs/auditoria.log
vault_admin secrets enable -path=kv -version=1 kv
vault_admin secrets enable -path=transit transit
vault_admin write -f transit/keys/kes-envoltura type=aes256-gcm96 exportable=false allow_plaintext_backup=false

log "Política y AppRole de KES"
vault_admin policy write kes /config-vault/kes.hcl
vault_admin policy write operador-respaldo /config-vault/operador-respaldo.hcl
vault_admin auth enable approle
vault_admin write auth/approle/role/kes token_policies=kes token_ttl=1h token_max_ttl=24h \
  secret_id_ttl=0 token_bound_cidrs=10.0.23.20/32 secret_id_bound_cidrs=10.0.23.20/32
clis 'VAULT_TOKEN="$(cat /secretos/vault/token-raiz)" vault read -field=role_id auth/approle/role/kes/role-id > /secretos/kes_vault_role_id
      VAULT_TOKEN="$(cat /secretos/vault/token-raiz)" vault write -f -field=secret_id auth/approle/role/kes/secret-id > /secretos/kes_vault_secret_id
      chmod 600 /secretos/kes_vault_role_id /secretos/kes_vault_secret_id'
log "Vault inicializado. Fragmentos: storage/.secretos/vault/custodio-*.fragmento"
