#!/usr/bin/env bash
# Paso 1 · Tolerancia a fallos con 4 unidades y paridad EC:2 (2 datos + 2 paridad por objeto).
#   - 1 nodo caído: lectura y escritura siguen (quórum de escritura = 3 unidades).
#   - 2 nodos caídos: lectura sigue (bastan 2 fragmentos), escritura se rechaza (no hay quórum).
#   - Al volver los nodos, el autosanado reconstruye los fragmentos que faltan.
source "$(dirname "$0")/lib.sh"
nueva_evidencia "paso1-tolerancia-$(date +%Y%m%d-%H%M%S)"
B=logiandes/lab-tolerancia
cli mc mb --ignore-existing "$B" >/dev/null

clis 'head -c 3145728 /dev/urandom > /tmp/base.bin; sha256sum /tmp/base.bin | cut -c1-64 > /tmp/base.sha'
anotar 00-estado-inicial.txt cli mc admin info logiandes
anotar 00-estado-inicial.txt cli mc cp /tmp/base.bin "$B/base.bin"

paso() {  # paso <archivo> <etiqueta>
  local f="$1" e="$2"
  anotar "$f" bash -c "docker exec almacen-cli mc admin info logiandes --json | docker exec -i almacen-cli jq -r '.info.servers[] | \"\(.endpoint) \(.state)\"'"
  anotar "$f" clis "mc cat $B/base.bin | sha256sum | cut -c1-64 | diff -q - /tmp/base.sha && echo 'LECTURA OK: sha256 coincide'"
  anotar "$f" clis "head -c 1048576 /dev/urandom > /tmp/$e.bin && timeout 60 mc cp --quiet /tmp/$e.bin $B/$e.bin && echo 'ESCRITURA OK' || echo 'ESCRITURA RECHAZADA'"
}

log "Se detiene minio4 (1 unidad caída)"
docker stop minio4 >/dev/null; sleep 5
paso 01-un-nodo-caido.txt escrito-con-3-nodos

log "Se detiene además minio3 (2 unidades caídas)"
docker stop minio3 >/dev/null; sleep 5
paso 02-dos-nodos-caidos.txt escrito-con-2-nodos

log "Se recuperan minio3 y minio4"
docker start minio3 minio4 >/dev/null
esperar_minio; sleep 10
anotar 03-recuperacion.txt cli mc admin info logiandes
anotar 03-recuperacion.txt cli mc admin heal -r --json "$B" 
anotar 03-recuperacion.txt cli mc ls --versions "$B"
# El objeto escrito con minio4 caído ya tiene su fragmento en la unidad de minio4 tras el sanado
anotar 03-recuperacion.txt docker exec minio4 ls -la /data/lab-tolerancia/escrito-con-3-nodos.bin/
anotar 03-recuperacion.txt clis "mc cat $B/base.bin | sha256sum | cut -c1-64 | diff -q - /tmp/base.sha && echo 'LECTURA OK tras recuperar'"
