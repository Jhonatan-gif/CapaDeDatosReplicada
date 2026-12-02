#!/bin/sh
# Genera una CA privada y los certificados de PostgreSQL/HAProxy y MinIO.
# Se ejecuta dentro de un contenedor:  docker compose run --rm tls-init
# Salida: data/tls/generados/  (en .gitignore: contiene claves privadas)
set -eu
apk add --no-cache openssl >/dev/null

OUT=/tls/generados
mkdir -p "$OUT/minio/CAs"
cd "$OUT"

if [ -f ca.key ]; then
  echo "Los certificados ya existen en data/tls/generados (bórralos para regenerar)."
  exit 0
fi

# CA
openssl req -x509 -newkey rsa:3072 -sha256 -days 365 -nodes \
  -keyout ca.key -out ca.crt -subj "/O=LogiAndes/CN=LogiAndes Data CA"

# PostgreSQL (los 3 nodos, la instancia de restauración y el nombre de HAProxy)
cat > pg.ext <<EOF
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:pg1,DNS:pg2,DNS:pg3,DNS:pg-restore,DNS:haproxy,DNS:localhost,IP:10.0.21.21,IP:10.0.21.22,IP:10.0.21.23,IP:10.0.21.10,IP:10.0.11.10,IP:127.0.0.1
EOF
openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/O=LogiAndes/CN=pg-pedidos"
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 -sha256 \
  -extfile pg.ext -out server.crt

# MinIO
cat > minio.ext <<EOF
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:minio,IP:10.0.21.30,IP:10.0.29.30
EOF
openssl req -newkey rsa:2048 -nodes -keyout minio/private.key -out minio.csr -subj "/O=LogiAndes/CN=minio"
openssl x509 -req -in minio.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 -sha256 \
  -extfile minio.ext -out minio/public.crt
cp ca.crt minio/CAs/ca.crt

rm -f ./*.csr ./*.ext
chmod 644 ./*.crt minio/public.crt minio/CAs/ca.crt
chmod 644 server.key minio/private.key   # el entrypoint copia server.key con 0600 dentro del nodo
echo "Certificados generados en data/tls/generados"
openssl x509 -in server.crt -noout -subject -ext subjectAltName
