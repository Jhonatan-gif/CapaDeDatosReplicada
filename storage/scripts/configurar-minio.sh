#!/usr/bin/env bash
# Paso 2 y 3 (configuración): claves KMS por dominio, buckets con versionado, cifrado por defecto
# SSE-KMS, cuotas, ciclo de vida, políticas IAM y una cuenta por servicio. Idempotente.
source "$(dirname "$0")/lib.sh"
umask 077

for i in $(seq 1 60); do clis 'curl -sf -o /dev/null https://s3.logiandes.local:9000/minio/health/cluster' && break; sleep 2; done
clis 'mc alias set logiandes https://s3.logiandes.local:9000 "$(cat /secretos/minio_root_user)" "$(cat /secretos/minio_root_password)" >/dev/null'
esperar_minio

# bucket | clave KMS | cuota | regla ILM
BUCKETS=(
  "pg-backups|clave-respaldos|100GiB|pg-backups"
  "documentos|clave-documentos|250GiB|documentos"
  "evidencias|clave-evidencias|600GiB|evidencias"
)
for b in "${BUCKETS[@]}"; do
  IFS='|' read -r bucket clave cuota ilm <<< "$b"
  log "Bucket $bucket (clave $clave, cuota $cuota)"
  cli mc mb --ignore-existing logiandes/"$bucket"
  cli mc version enable logiandes/"$bucket"
  # La clave por defecto solo se asigna la PRIMERA vez: después la cambia la rotación
  # (docs/runbooks/gestion-de-claves.md) y este script no debe revertirla.
  cifrado="$(cli mc encrypt info logiandes/"$bucket" 2>/dev/null || true)"
  if [[ "$cifrado" == *sse-kms* ]]; then
    echo "cifrado ya configurado: $cifrado"
  else
    cli mc admin kms key create logiandes "$clave"
    cli mc encrypt set sse-kms "$clave" logiandes/"$bucket"
  fi
  cli mc quota set logiandes/"$bucket" --size "$cuota"
  cli mc ilm import logiandes/"$bucket" < "minio/ilm/$ilm.json"
done

log "Políticas IAM (minio/politicas/*.json)"
for p in pgbackrest-respaldo pgbackrest-expiracion documentos-servicio evidencias-servicio auditoria-lectura; do
  cli mc admin policy create logiandes "$p" "/config-minio/politicas/$p.json"
done

# usuario | política
CUENTAS=(
  "svc-pgbackrest|pgbackrest-respaldo"
  "svc-pgbackrest-expira|pgbackrest-expiracion"
  "svc-documentos|documentos-servicio"
  "svc-evidencias|evidencias-servicio"
  "auditoria|auditoria-lectura"
)
for c in "${CUENTAS[@]}"; do
  IFS='|' read -r usuario politica <<< "$c"
  f="$SECRETOS/cuentas/$usuario"
  [ -s "$f" ] || head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 40 > "$f"
  log "Cuenta $usuario -> política $politica"
  clis "mc admin user add logiandes $usuario \"\$(cat /secretos/cuentas/$usuario)\" >/dev/null"
  cli mc admin policy attach logiandes "$politica" --user "$usuario" 2>/dev/null || true
  # alias del cliente mc para probar como ese servicio
  clis "mc alias set $usuario https://s3.logiandes.local:9000 $usuario \"\$(cat /secretos/cuentas/$usuario)\" >/dev/null"
done
log "Configuración aplicada"
