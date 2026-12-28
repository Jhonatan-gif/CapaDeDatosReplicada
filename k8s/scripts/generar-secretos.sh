#!/usr/bin/env bash
# Genera los secretos de la Tarea 6 en k8s/.secretos/ (ignorado por Git). No sobrescribe.
#   keycloak_bd           contraseña del rol «keycloak» en el PostgreSQL de la Tarea 3
#   keycloak_admin        administrador inicial de Keycloak (solo accesible dentro del clúster)
#   cliente_farmasur      secreto del cliente confidencial integracion-farmasur
#   cliente_auditoria     secreto del cliente confidencial integracion-auditoria
#   usuario_*             contraseñas de los usuarios de prueba del realm
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .secretos
gen() { [ -s ".secretos/$1" ] || openssl rand -hex "$2" | tr -d '\r\n' > ".secretos/$1"; }
gen keycloak_bd 24
gen keycloak_admin 24
gen cliente_farmasur 32
gen cliente_auditoria 32
for u in despachador1 auditor1 cliente1; do gen "usuario_$u" 16; done
chmod 600 .secretos/* 2>/dev/null || true
echo "Secretos en k8s/.secretos/: $(ls .secretos | tr '\n' ' ')"
