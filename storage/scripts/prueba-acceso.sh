#!/usr/bin/env bash
# Paso 2 · Mínimo privilegio: cada cuenta prueba LIST/GET/PUT/DELETE sobre los tres buckets,
# desde la red de aplicación (alias s3.logiandes.local), y se compara con lo esperado.
# Además: operaciones administrativas denegadas a las cuentas de servicio y prueba de cuota.
source "$(dirname "$0")/lib.sh"
nueva_evidencia "paso2-acceso-$(date +%Y%m%d-%H%M%S)"
BUCKETS=(pg-backups documentos evidencias)
CUENTAS=(svc-pgbackrest svc-pgbackrest-expira svc-documentos svc-evidencias auditoria)

# Esperado: cadena de 4 letras L G P D por bucket (S = permitido, N = denegado)
esperado() {
  case "$1:$2" in
    svc-pgbackrest:pg-backups)        echo SSSN ;;
    svc-pgbackrest-expira:pg-backups) echo SSSS ;;
    svc-documentos:documentos)        echo SSSN ;;
    svc-evidencias:evidencias)        echo SSSN ;;
    auditoria:*)                      echo SSNN ;;
    *)                                echo NNNN ;;
  esac
}

log "Preparando objetos de prueba (como administrador)"
clis 'echo "objeto semilla" > /tmp/semilla.txt; echo "objeto de prueba" > /tmp/prueba.txt'
for b in "${BUCKETS[@]}"; do
  cli mc cp -q /tmp/semilla.txt "logiandes/$b/lab-acceso/semilla.txt" >/dev/null
  for c in "${CUENTAS[@]}"; do cli mc cp -q /tmp/semilla.txt "logiandes/$b/lab-acceso/borrable-$c.txt" >/dev/null; done
done

prueba() { if clis "$1" >/dev/null 2>&1; then echo S; else echo N; fi; }
OK=0; FALLOS=0
{
  printf '%-22s %-11s %-6s %-6s %-6s %-6s %-9s %-9s %s\n' CUENTA BUCKET LIST GET PUT DELETE ESPERADO OBTENIDO RESULTADO
  for c in "${CUENTAS[@]}"; do
    for b in "${BUCKETS[@]}"; do
      L=$(prueba "mc ls $c/$b/lab-acceso/")
      G=$(prueba "mc cat $c/$b/lab-acceso/semilla.txt")
      P=$(prueba "mc cp -q /tmp/prueba.txt $c/$b/lab-acceso/escrito-por-$c.txt")
      D=$(prueba "mc rm $c/$b/lab-acceso/borrable-$c.txt")
      O="$L$G$P$D"; E=$(esperado "$c" "$b")
      if [ "$O" = "$E" ]; then R=OK; OK=$((OK+1)); else R=FALLO; FALLOS=$((FALLOS+1)); fi
      sim() { [ "$1" = S ] && echo permite || echo DENIEGA; }
      printf '%-22s %-11s %-6s %-6s %-6s %-6s %-9s %-9s %s\n' "$c" "$b" "$(sim $L)" "$(sim $G)" "$(sim $P)" "$(sim $D)" "$E" "$O" "$R"
    done
  done
  echo "Combinaciones como se esperaba: $OK de $((OK+FALLOS))"
} | tee "$EVID/01-matriz-acceso.txt"

# Mensaje literal de S3 al denegar (para el informe)
anotar 02-denegaciones-literal.txt cli mc rm svc-pgbackrest/pg-backups/lab-acceso/semilla.txt
anotar 02-denegaciones-literal.txt cli mc cat svc-documentos/evidencias/lab-acceso/semilla.txt
anotar 02-denegaciones-literal.txt cli mc cp -q /tmp/prueba.txt auditoria/documentos/lab-acceso/intruso.txt
anotar 02-denegaciones-literal.txt cli mc admin info svc-documentos
anotar 02-denegaciones-literal.txt cli mc admin user list svc-pgbackrest
anotar 02-denegaciones-literal.txt cli mc ls auditoria
anotar 02-denegaciones-literal.txt cli mc version info auditoria/documentos
anotar 02-denegaciones-literal.txt cli mc encrypt info auditoria/documentos

# Configuración resultante de cada bucket
for b in "${BUCKETS[@]}"; do
  anotar 03-configuracion-buckets.txt cli mc version info "logiandes/$b"
  anotar 03-configuracion-buckets.txt cli mc encrypt info "logiandes/$b"
  anotar 03-configuracion-buckets.txt cli mc quota info "logiandes/$b"
  anotar 03-configuracion-buckets.txt cli mc ilm rule ls "logiandes/$b"
done
anotar 03-configuracion-buckets.txt cli mc admin user list logiandes
anotar 03-configuracion-buckets.txt cli mc admin policy entities logiandes

# Cuota: bucket de laboratorio con 1 MiB. MinIO la aplica contra el uso que calcula su escáner en
# segundo plano, así que se reintenta cada 15 s y se registra cuándo empieza a rechazar.
cli mc mb --ignore-existing logiandes/lab-cuota >/dev/null
cli mc quota set logiandes/lab-cuota --size 1MiB >/dev/null
clis 'head -c 614400 /dev/urandom > /tmp/600k.bin'
anotar 04-cuota.txt cli mc quota info logiandes/lab-cuota
INI=$(date +%s)
for i in $(seq 1 30); do
  if cli mc cp -q /tmp/600k.bin "logiandes/lab-cuota/archivo-$i.bin" >/dev/null 2>"$EVID/.err"; then
    echo "t+$(( $(date +%s) - INI ))s archivo-$i (600 KiB): ACEPTADO" | tee -a "$EVID/04-cuota.txt"
  else
    echo "t+$(( $(date +%s) - INI ))s archivo-$i (600 KiB): RECHAZADO -> $(grep -o 'ERROR.*' "$EVID/.err" | head -1)" | tee -a "$EVID/04-cuota.txt"
    break
  fi
  sleep 15
done
rm -f "$EVID/.err"
anotar 04-cuota.txt cli mc du logiandes/lab-cuota
cli mc rb --force logiandes/lab-cuota >/dev/null

# Limpieza de los objetos de prueba (como administrador, todas las versiones)
for b in "${BUCKETS[@]}"; do cli mc rm -r --versions --force "logiandes/$b/lab-acceso/" >/dev/null 2>&1 || true; done
[ "$FALLOS" -eq 0 ]
