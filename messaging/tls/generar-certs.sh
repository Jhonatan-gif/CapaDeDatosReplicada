#!/bin/sh
# Autoridad de certificación propia de la mensajería (Tarea 5) y certificados de
# los tres nodos RabbitMQ. Se ejecuta UNA vez; las claves privadas quedan en
# messaging/tls/generados/ (ignorado por Git) y nunca se suben al repositorio.
#   uso: sh generar-certs.sh <directorio-salida>
set -eu
SALIDA="${1:-/tls/generados}"
DIAS=825
mkdir -p "$SALIDA"
cd "$SALIDA"

if [ -f ca.key ]; then
  echo "La CA ya existe en $SALIDA; no se regenera (bórrela a mano para rotarla)."
  exit 0
fi

openssl req -x509 -new -nodes -newkey rsa:3072 -sha256 -days 3650 \
  -keyout ca.key -out ca.crt \
  -subj "/O=LogiAndes/OU=Laboratorio/CN=LogiAndes CA Mensajeria"

for n in 1 2 3; do
  d="rabbit$n"; mkdir -p "$d"
  cat > "$d/ext.cnf" <<EXT
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
# serverAuth: AMQPS y HTTPS; clientAuth: el nodo también es cliente en la
# distribución Erlang con TLS (tráfico entre nodos del clúster)
extendedKeyUsage=serverAuth,clientAuth
subjectAltName=DNS:rabbit$n,DNS:rabbit$n.mensajeria.logiandes.local,DNS:localhost,IP:10.0.13.1$n,IP:127.0.0.1
EXT
  openssl req -new -nodes -newkey rsa:2048 -keyout "$d/nodo.key" -out "$d/nodo.csr" \
    -subj "/O=LogiAndes/OU=Mensajeria/CN=rabbit$n"
  openssl x509 -req -in "$d/nodo.csr" -CA ca.crt -CAkey ca.key -CAcreateserial \
    -days $DIAS -sha256 -extfile "$d/ext.cnf" -out "$d/nodo.crt"
  cp ca.crt "$d/ca.crt"
  rm -f "$d/nodo.csr" "$d/ext.cnf"
done
mkdir -p ca-publica && cp ca.crt ca-publica/ca.crt
echo "Certificados generados en $SALIDA"
