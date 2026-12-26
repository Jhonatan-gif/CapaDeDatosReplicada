#!/bin/bash
# CA propia del laboratorio y certificados TLS del almacenamiento (MinIO, KES, Vault y clientes mTLS).
# Se ejecuta dentro de la imagen de herramientas:  scripts/generar-certs.sh
# Salida: storage/tls/generados/ (en .gitignore). Ninguna clave privada llega al repositorio.
#
#   ca.crt / ca.key                  CA "LogiAndes Lab Almacenamiento" (ECDSA P-256, 2 años)
#   minioN/public.crt, private.key   servidor de cada nodo MinIO (+ CAs/ca.crt para el tráfico entre nodos)
#   minio-kes/cliente.crt, .key      identidad mTLS de MinIO ante KES
#   kes/servidor.crt, .key           servidor KES (+ copia pública de los certificados de sus clientes)
#   operador/kes-admin.crt, .key     identidad mTLS del operador ante KES (borrado/inventario de claves)
#   vault/vault.crt, .key            listener TLS de Vault
set -euo pipefail
OUT="${1:-/tls/generados}"
DIAS=825
mkdir -p "$OUT"
cd "$OUT"

if [ -f ca.key ]; then
  echo "La CA y los certificados ya existen en $OUT; no se regeneran (bórralos a mano para rotarlos)."
  exit 0
else
  openssl ecparam -name prime256v1 -genkey -noout -out ca.key
  openssl req -x509 -new -key ca.key -sha256 -days 1095 -out ca.crt \
    -subj "/O=LogiAndes/OU=Laboratorio/CN=LogiAndes Lab Almacenamiento CA" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
    -addext "keyUsage=critical,keyCertSign,cRLSign"
fi

# emitir <dir> <base> <CN> <uso: server|client> <SAN>
emitir() {
  local dir="$1" base="$2" cn="$3" uso="$4" san="$5" eku
  mkdir -p "$dir"
  [ "$uso" = server ] && eku="serverAuth" || eku="clientAuth"
  openssl ecparam -name prime256v1 -genkey -noout -out "$dir/$base.key"
  openssl req -new -key "$dir/$base.key" -subj "/O=LogiAndes/CN=$cn" -out "$dir/$base.csr"
  {
    echo "basicConstraints=critical,CA:FALSE"
    echo "keyUsage=critical,digitalSignature,keyEncipherment"
    echo "extendedKeyUsage=$eku"
    [ -n "$san" ] && echo "subjectAltName=$san"
  } > "$dir/$base.ext"
  openssl x509 -req -in "$dir/$base.csr" -CA ca.crt -CAkey ca.key -CAcreateserial \
    -days "$DIAS" -sha256 -extfile "$dir/$base.ext" -out "$dir/$base.crt" 2>/dev/null
  rm -f "$dir/$base.csr" "$dir/$base.ext"
  chmod 0644 "$dir/$base.key"   # bind mount de solo lectura; los contenedores corren con otros UID
}

# --- Nodos MinIO: nombre propio, nombre de servicio S3 compartido y localhost
for i in 1 2 3 4; do
  emitir "minio$i" servidor "minio$i.almacen.logiandes.local" server \
    "DNS:minio$i.almacen.logiandes.local,DNS:minio$i,DNS:s3.logiandes.local,DNS:localhost,IP:127.0.0.1"
  mv "minio$i/servidor.crt" "minio$i/public.crt"
  mv "minio$i/servidor.key" "minio$i/private.key"
  mkdir -p "minio$i/CAs" && cp ca.crt "minio$i/CAs/ca.crt"
done

# --- Clientes mTLS de KES
emitir minio-kes cliente "minio-almacen" client ""
emitir operador kes-admin "operador-claves" client ""

# --- KES y Vault
emitir kes servidor "kes.almacen.logiandes.local" server \
  "DNS:kes.almacen.logiandes.local,DNS:kes,DNS:localhost,IP:127.0.0.1"
cp ca.crt kes/ca.crt
cp minio-kes/cliente.crt kes/cliente-minio.crt      # solo la parte pública
cp operador/kes-admin.crt kes/cliente-admin.crt
emitir vault vault "vault.claves.logiandes.local" server \
  "DNS:vault.claves.logiandes.local,DNS:vault,DNS:localhost,IP:127.0.0.1"
cp ca.crt vault/ca.crt

# --- CA pública para los clientes S3 (pgBackRest, servicios)
mkdir -p ca-publica && cp ca.crt ca-publica/ca.crt

echo "Certificados emitidos en $OUT:"
for c in minio1/public.crt minio2/public.crt minio3/public.crt minio4/public.crt \
         minio-kes/cliente.crt operador/kes-admin.crt kes/servidor.crt vault/vault.crt; do
  printf '  %-24s %s\n' "$c" "$(openssl x509 -in "$c" -noout -subject -enddate | tr '\n' ' ')"
  openssl verify -CAfile ca.crt "$c" >/dev/null
done
