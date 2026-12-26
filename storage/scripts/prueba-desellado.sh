#!/usr/bin/env bash
# Paso 3 · Qué pasa tras un reinicio de Vault y cómo se recupera el servicio (runbook de desellado).
#  1. Se reinician Vault y KES (como tras un corte de energía del host de claves).
#  2. Vault arranca SELLADO: KES no obtiene claves y MinIO no puede cifrar ni descifrar objetos SSE-KMS
#     (fallo seguro: nadie lee datos cifrados sin la intervención de los custodios).
#  3. Tres custodios distintos (2, 4 y 5) aportan sus fragmentos; el servicio vuelve sin reconfigurar nada.
source "$(dirname "$0")/lib.sh"
nueva_evidencia "paso3-desellado-$(date +%Y%m%d-%H%M%S)"
clis 'echo "foto de entrega 0001 (sintética)" > /tmp/foto.jpg'
anotar 01-antes.txt cli mc cp -q /tmp/foto.jpg svc-evidencias/evidencias/2026/12/foto-0001.jpg
anotar 01-antes.txt cli mc stat svc-evidencias/evidencias/2026/12/foto-0001.jpg

log "Reinicio de Vault y KES"
INI=$(date +%s)
docker restart vault >/dev/null; sleep 3; docker restart kes >/dev/null; sleep 5
anotar 02-sellado.txt cli vault status
anotar 02-sellado.txt docker ps --filter name=^/kes$ --format '{{.Names}} {{.Status}}'
anotar 02-sellado.txt bash -c "docker logs --since 30s kes 2>&1 | tail -5"
anotar 02-sellado.txt cli mc admin kms key status logiandes clave-evidencias
anotar 02-sellado.txt cli timeout 30 mc cp -q /tmp/foto.jpg svc-evidencias/evidencias/2026/12/foto-0002.jpg
anotar 02-sellado.txt cli timeout 30 mc cat svc-evidencias/evidencias/2026/12/foto-0001.jpg

log "Desellado con los custodios 2, 4 y 5"
anotar 03-desellado.txt bash scripts/vault-desellar.sh 2 4 5
docker ps --filter name=^/kes$ --filter status=running -q | grep -q . || { log "KES no está en ejecución: se arranca"; docker start kes >/dev/null; }
for i in $(seq 1 30); do cli mc admin kms key status logiandes clave-evidencias >/dev/null 2>&1 && break; sleep 2; done
FIN=$(date +%s)
anotar 04-despues.txt cli mc admin kms key status logiandes clave-evidencias
anotar 04-despues.txt cli mc cat svc-evidencias/evidencias/2026/12/foto-0001.jpg
anotar 04-despues.txt cli mc cp -q /tmp/foto.jpg svc-evidencias/evidencias/2026/12/foto-0002.jpg
anotar 04-despues.txt cli mc stat svc-evidencias/evidencias/2026/12/foto-0002.jpg
echo "Tiempo desde el reinicio hasta el servicio restablecido: $((FIN-INI)) s (incluye la espera deliberada de la prueba)" | tee -a "$EVID/04-despues.txt"
