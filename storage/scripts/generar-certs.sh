#!/usr/bin/env bash
# Emite la CA del laboratorio y los certificados (ver tls/generar-certs.sh). No usa red.
source "$(dirname "$0")/lib.sh"
docker run --rm -v "$ALMACEN/tls:/tls" logiandes/almacen-cli:1.0 bash /tls/generar-certs.sh /tls/generados
