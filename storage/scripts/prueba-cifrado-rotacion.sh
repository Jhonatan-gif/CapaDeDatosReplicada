#!/usr/bin/env bash
# Paso 3 · Cifrado en reposo SSE-KMS con claves en Vault y rotación sin pérdida de acceso.
#  A. Objeto en "documentos" cifrado con clave-documentos; en disco no hay texto en claro.
#  B. Rotación: clave-documentos-2 como clave por defecto; lo nuevo usa la 2, lo viejo se sigue leyendo.
#  C. Re-cifrado de los objetos viejos (copia sobre sí mismos) y verificación.
#  D. Retiro prematuro de la clave vieja: la versión no actual queda ilegible (por qué se verifica antes).
#  E. Recuperación de la clave desde la instantánea Raft de Vault (procedimiento de recuperación).
#  F. Retiro correcto: purga de versiones que aún usan la clave vieja y luego retiro.
source "$(dirname "$0")/lib.sh"
nueva_evidencia "paso3-cifrado-rotacion-$(date +%Y%m%d-%H%M%S)"
D=logiandes/documentos/2026/12
clave_de() { cli mc stat --json "$@" </dev/null | cli jq -r '.metadata["X-Amz-Server-Side-Encryption-Aws-Kms-Key-Id"] // "sin cifrar"'; }

log "A. Subida como svc-documentos con la clave por defecto del bucket"
clis 'for i in $(seq 1 400); do echo "LOGIANDES GUIA 0001 | Cliente Ferreteria Ejemplo S.A. | RUC 1790000000001 | Av. Amazonas N00-00, Quito"; done > /tmp/guia-0001.pdf
      for i in $(seq 1 400); do echo "LOGIANDES GUIA 0002 | Cliente Comercial Demo Cia. Ltda. | RUC 1790000000002 | Av. 6 de Diciembre, Quito"; done > /tmp/guia-0002.pdf
      sha256sum /tmp/guia-0001.pdf /tmp/guia-0002.pdf > /tmp/guias.sha'
anotar 01-cifrado-por-defecto.txt cli mc encrypt info logiandes/documentos
anotar 01-cifrado-por-defecto.txt cli mc cp -q /tmp/guia-0001.pdf svc-documentos/documentos/2026/12/guia-0001.pdf
anotar 01-cifrado-por-defecto.txt cli mc stat svc-documentos/documentos/2026/12/guia-0001.pdf

log "A. En disco: el mismo contenido sin cifrar (bucket de laboratorio) frente a documentos"
cli mc mb --ignore-existing logiandes/lab-sin-cifrar >/dev/null
cli mc cp -q /tmp/guia-0001.pdf logiandes/lab-sin-cifrar/guia-0001.pdf >/dev/null
for n in 1 2 3 4; do
  anotar 02-en-disco.txt docker exec minio$n sh -c "printf 'minio$n  lab-sin-cifrar: %s apariciones   documentos: %s apariciones\n' \
    \$(cat /data/lab-sin-cifrar/guia-0001.pdf/xl.meta /data/lab-sin-cifrar/guia-0001.pdf/*/part.* 2>/dev/null | grep -a -c 'Ferreteria Ejemplo') \
    \$(cat /data/documentos/2026/12/guia-0001.pdf/xl.meta /data/documentos/2026/12/guia-0001.pdf/*/part.* 2>/dev/null | grep -a -c 'Ferreteria Ejemplo')"
done

log "A. Dónde está la clave: Vault guarda clave-documentos envuelta por Transit"
anotar 03-claves-en-vault.txt cli kes key ls
anotar 03-claves-en-vault.txt vault_admin list kv/logiandes
anotar 03-claves-en-vault.txt clis 'VAULT_TOKEN="$(cat /secretos/vault/token-raiz)" vault read -format=json kv/logiandes/clave-documentos | jq -r ".data | to_entries[] | \"\(.key) = \(.value|tostring|.[0:40])... (\(.value|tostring|length) caracteres)\""'
anotar 03-claves-en-vault.txt vault_admin read -format=json transit/keys/kes-envoltura
anotar 03-claves-en-vault.txt docker exec vault sh -c "grep -c 'kv/logiandes' /vault/logs/auditoria.log; tail -n 1 /vault/logs/auditoria.log | head -c 600; echo"

log "B. Rotación: clave-documentos-2 como clave por defecto"
anotar 04-rotacion.txt cli mc admin kms key create logiandes clave-documentos-2
anotar 04-rotacion.txt cli mc encrypt set sse-kms clave-documentos-2 logiandes/documentos
anotar 04-rotacion.txt cli mc encrypt info logiandes/documentos
anotar 04-rotacion.txt cli mc cp -q /tmp/guia-0002.pdf svc-documentos/documentos/2026/12/guia-0002.pdf
anotar 04-rotacion.txt cli mc stat svc-documentos/documentos/2026/12/guia-0002.pdf
anotar 04-rotacion.txt cli mc stat svc-documentos/documentos/2026/12/guia-0001.pdf
anotar 04-rotacion.txt clis 'mc cat svc-documentos/documentos/2026/12/guia-0001.pdf | sha256sum | cut -c1-64; grep guia-0001 /tmp/guias.sha | cut -c1-64'

log "C. Re-cifrado de los objetos que aún usan clave-documentos"
anotar 05-recifrado.txt bash scripts/reencriptar-bucket.sh documentos clave-documentos clave-documentos-2
anotar 05-recifrado.txt cli mc ls --versions logiandes/documentos/2026/12/
V_ANT="$(cli mc ls --versions --json logiandes/documentos/2026/12/guia-0001.pdf | cli jq -rs 'min_by(.versionOrdinal).versionId')"
echo "versión no actual de guia-0001: $V_ANT" | tee -a "$EVID/05-recifrado.txt"
{
  echo "guia-0001 (actual):     $(clave_de $D/guia-0001.pdf)"
  echo "guia-0001 (no actual):  $(clave_de --version-id "$V_ANT" $D/guia-0001.pdf)"
  echo "guia-0002 (actual):     $(clave_de $D/guia-0002.pdf)"
} | tee -a "$EVID/05-recifrado.txt"
anotar 05-recifrado.txt clis "mc cat $D/guia-0001.pdf | sha256sum | cut -c1-64; grep guia-0001 /tmp/guias.sha | cut -c1-64"

log "D. Respaldo de Vault (instantánea Raft) con un token de alcance mínimo, antes de retirar nada"
clis 'mkdir -p /secretos/respaldos-vault; T=$(VAULT_TOKEN="$(cat /secretos/vault/token-raiz)" vault token create -policy=operador-respaldo -ttl=10m -field=token)
      VAULT_TOKEN=$T vault operator raft snapshot save /secretos/respaldos-vault/vault-antes-de-retiro.snap && ls -la /secretos/respaldos-vault/
      VAULT_TOKEN=$T vault token revoke -self' | tee -a "$EVID/06-retiro-prematuro.txt"

log "D. Retiro PREMATURO de clave-documentos (aún la usa la versión no actual)"
anotar 06-retiro-prematuro.txt cli mc admin kms key list logiandes
anotar 06-retiro-prematuro.txt cli kes key rm clave-documentos
anotar 06-retiro-prematuro.txt cli kes key ls
anotar 06-retiro-prematuro.txt clis "mc cat $D/guia-0001.pdf | sha256sum | cut -c1-64"
anotar 06-retiro-prematuro.txt clis "mc cat $D/guia-0002.pdf | sha256sum | cut -c1-64"
anotar 06-retiro-prematuro.txt cli mc cat --version-id "$V_ANT" $D/guia-0001.pdf

log "E. Recuperación de la clave: restauración de la instantánea de Vault"
anotar 07-recuperacion-clave.txt vault_admin operator raft snapshot restore /secretos/respaldos-vault/vault-antes-de-retiro.snap
sleep 3
anotar 07-recuperacion-clave.txt cli vault status -format=json
anotar 07-recuperacion-clave.txt cli kes key ls
anotar 07-recuperacion-clave.txt clis "mc cat --version-id $V_ANT $D/guia-0001.pdf | sha256sum | cut -c1-64; grep guia-0001 /tmp/guias.sha | cut -c1-64"

log "F. Retiro correcto: purgar versiones que usan la clave vieja, verificar y luego retirar"
{
  echo "Inventario de versiones por clave (todos los buckets):"
  for b in documentos evidencias pg-backups; do
    cli mc ls --versions --recursive --json "logiandes/$b" | cli jq -r 'select(.type=="file" and (.isDeleteMarker|not)) | "\(.key) \(.versionId)"' |
    while read -r k v; do echo "  $b/$k [$v] -> $(clave_de --version-id "$v" "logiandes/$b/$k")"; done
  done
} | tee "$EVID/08-retiro-correcto.txt"
anotar 08-retiro-correcto.txt cli mc rm --version-id "$V_ANT" $D/guia-0001.pdf
anotar 08-retiro-correcto.txt cli kes key rm clave-documentos
anotar 08-retiro-correcto.txt cli kes key ls
anotar 08-retiro-correcto.txt cli mc ls --versions logiandes/documentos/2026/12/
anotar 08-retiro-correcto.txt clis "mc cat svc-documentos/documentos/2026/12/guia-0001.pdf | sha256sum | cut -c1-64; mc cat svc-documentos/documentos/2026/12/guia-0002.pdf | sha256sum | cut -c1-64; cat /tmp/guias.sha"
