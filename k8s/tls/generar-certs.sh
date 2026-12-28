#!/bin/sh
# CA propia del borde y la identidad (Tarea 6) y certificados de:
#   - borde (Nginx + ModSecurity): api.logiandes.local y auth.logiandes.local
#   - Keycloak: keycloak.identidad.svc (lo usan el borde y istiod para leer el JWKS)
# Se ejecuta UNA vez; las claves privadas quedan en k8s/tls/generados/ (ignorado por Git).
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
  -subj "/O=LogiAndes/OU=Laboratorio/CN=LogiAndes CA Borde e Identidad"

emitir() {  # emitir <nombre> <CN> <SAN>
  d="$1"; mkdir -p "$d"
  printf 'basicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=%s\n' "$3" > "$d/ext.cnf"
  openssl req -new -nodes -newkey rsa:2048 -keyout "$d/tls.key" -out "$d/tls.csr" -subj "/O=LogiAndes/OU=Borde/CN=$2"
  openssl x509 -req -in "$d/tls.csr" -CA ca.crt -CAkey ca.key -CAcreateserial \
    -days $DIAS -sha256 -extfile "$d/ext.cnf" -out "$d/tls.crt"
  rm -f "$d/tls.csr" "$d/ext.cnf"
}
emitir borde    api.logiandes.local "DNS:api.logiandes.local,DNS:auth.logiandes.local"
emitir keycloak keycloak.identidad.svc "DNS:keycloak.identidad.svc,DNS:keycloak.identidad.svc.cluster.local,DNS:keycloak"
mkdir -p ca-publica && cp ca.crt ca-publica/ca.crt
echo "Certificados generados en $SALIDA"
