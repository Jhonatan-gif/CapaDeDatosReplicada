#!/usr/bin/env bash
# Desella Vault con 3 de los 5 fragmentos (umbral Shamir). Ver docs/runbooks/vault-desellado.md.
# En el laboratorio los fragmentos están en .secretos/vault/; en producción cada custodio
# ejecuta "vault operator unseal" con el suyo, por separado, y nadie tiene los 3.
# Uso: vault-desellar.sh [n1 n2 n3]   (números de custodio; por defecto 1 3 5)
source "$(dirname "$0")/lib.sh"
CUSTODIOS=("${@:-1 3 5}")
read -r -a CUSTODIOS <<< "${CUSTODIOS[*]}"
for n in "${CUSTODIOS[@]}"; do
  [ "$(vault_sellado)" = "false" ] && break
  log "Fragmento del custodio $n"
  clis "vault operator unseal \"\$(cat /secretos/vault/custodio-$n.fragmento)\" >/dev/null"
  clis "vault status -format=json | jq -c '{sellado: .sealed, progreso: .progress, umbral: .t}'; true"
done
[ "$(vault_sellado)" = "false" ] && log "Vault DESELLADO" || { log "Vault sigue sellado"; exit 1; }
