#!/usr/bin/env bash
# Vuelve a cifrar con una clave nueva los objetos (versión actual) de un bucket que aún usan otra.
# Copia cada objeto sobre sí mismo con SSE-KMS = clave nueva; MinIO genera una clave de datos nueva.
# La versión anterior queda como versión no actual, todavía cifrada con la clave vieja.
# Uso: reencriptar-bucket.sh <bucket> <clave-vieja> <clave-nueva>
source "$(dirname "$0")/lib.sh"
B="$1"; VIEJA="$2"; NUEVA="$3"; n=0
while read -r obj; do
  clave="$(cli mc stat --json "logiandes/$B/$obj" </dev/null | cli jq -r '.metadata["X-Amz-Server-Side-Encryption-Aws-Kms-Key-Id"] // "-"')"
  [ "$clave" = "arn:aws:kms:$VIEJA" ] || continue
  cli mc cp -q --enc-kms "logiandes/$B/=$NUEVA" "logiandes/$B/$obj" "logiandes/$B/$obj" </dev/null >/dev/null
  echo "re-cifrado: $B/$obj  $VIEJA -> $NUEVA"; n=$((n+1))
done < <(cli mc find "logiandes/$B" --print '{}' | sed "s#^logiandes/$B/##")
echo "Objetos re-cifrados: $n"
