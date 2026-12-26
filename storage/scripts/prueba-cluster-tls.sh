#!/usr/bin/env bash
# Paso 1 · Evidencia del modo distribuido, la paridad EC:2 y TLS en cada salto:
#   cliente -> MinIO (s3.logiandes.local), MinIO <-> MinIO, MinIO -> KES (mTLS), KES -> Vault.
source "$(dirname "$0")/lib.sh"
nueva_evidencia "paso1-cluster-tls-$(date +%Y%m%d-%H%M%S)"

anotar 01-mc-admin-info.txt cli mc admin info logiandes
anotar 02-clase-almacenamiento.txt cli mc admin config get logiandes storage_class
anotar 02-clase-almacenamiento.txt docker exec minio1 sh -c 'env | grep ^MINIO_STORAGE_CLASS'
anotar 03-argumentos-servidor.txt docker inspect minio1 --format '{{join .Config.Cmd " "}}'

# TLS hacia cada nodo, verificando la cadena contra la CA del laboratorio
for n in 1 2 3 4; do
  anotar 04-tls-minio.txt clis "echo | openssl s_client -connect minio$n.almacen.logiandes.local:9000 -servername minio$n.almacen.logiandes.local -CAfile /tls/ca.crt 2>/dev/null | grep -E 'subject=|issuer=|Protocol|Cipher is|Verify return code'"
done
# HTTP en claro: el puerto 9000 solo habla TLS
anotar 05-http-en-claro-rechazado.txt clis "curl -sS -m 5 -o /dev/null -w 'HTTP %{http_code}\n' http://minio1.almacen.logiandes.local:9000/minio/health/live; true"
anotar 05-http-en-claro-rechazado.txt clis "curl -sS -m 5 -o /dev/null -w 'HTTPS %{http_code}\n' https://minio1.almacen.logiandes.local:9000/minio/health/live"

# KES exige certificado de cliente (mTLS): sin él, el handshake falla
anotar 06-kes-mtls.txt clis "echo | openssl s_client -connect kes.almacen.logiandes.local:7373 -CAfile /tls/ca.crt 2>&1 | grep -E 'Protocol|Verify return code|alert|error' | head -4"
anotar 06-kes-mtls.txt clis "curl -sS -m 5 https://kes.almacen.logiandes.local:7373/v1/status 2>&1 | head -2; true"
anotar 06-kes-mtls.txt clis "curl -sS -m 5 --cert /operador/kes-admin.crt --key /operador/kes-admin.key https://kes.almacen.logiandes.local:7373/v1/status | jq -c '{version,uptime}'"
anotar 06-kes-mtls.txt cli mc admin kms key status logiandes

# Vault solo TLS y alcanzable únicamente desde la red de claves (MinIO no lo ve)
anotar 07-vault-tls.txt clis "echo | openssl s_client -connect vault.claves.logiandes.local:8200 -CAfile /tls/ca.crt 2>/dev/null | grep -E 'subject=|Protocol|Verify return code'"
anotar 07-vault-tls.txt docker exec minio1 sh -c 'curl -sS -m 4 -k https://vault.claves.logiandes.local:8200/v1/sys/health 2>&1 | head -1; true'
anotar 07-vault-tls.txt cli vault status

anotar 08-redes.txt bash -c "for c in minio1 minio2 minio3 minio4 kes vault almacen-cli; do printf '%-12s ' \$c; docker inspect \$c --format '{{range \$k,\$v := .NetworkSettings.Networks}}{{\$k}}={{\$v.IPAddress}} {{end}}'; done"
