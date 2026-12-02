#!/usr/bin/env bash
# Funciones comunes de los scripts de la Tarea 3. Se usa con:  source scripts/lib.sh
set -euo pipefail
export MSYS_NO_PATHCONV=1          # Git Bash en Windows: no reescribir rutas /etc/... de los contenedores

DATA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$DATA_DIR"

if [ ! -f .env ]; then
  echo "Falta data/.env. Ejecuta primero: scripts/generar-secretos.sh" >&2
  exit 1
fi
set -a; . ./.env; set +a

NODOS=(pg1 pg2 pg3)
PATRONI_CFG=/etc/patroni/patroni.yml

log() { printf '\033[1;34m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }

corriendo() { [ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null || echo false)" = "true" ]; }

nodo_vivo() {
  local n
  for n in "${NODOS[@]}"; do corriendo "$n" && { echo "$n"; return 0; }; done
  return 1
}

patronictl() { docker exec "$(nodo_vivo)" patronictl -c "$PATRONI_CFG" "$@"; }

# Nombre del líder actual según Patroni (vacío si no hay)
lider_actual() {
  patronictl list 2>/dev/null | awk -F'|' '$4 ~ /Leader/ { gsub(/ /, "", $2); print $2 }'
}

esperar_lider() {
  local i l
  for i in $(seq 1 "${1:-90}"); do
    l="$(lider_actual || true)"
    [ -n "$l" ] && { echo "$l"; return 0; }
    sleep 1
  done
  echo "No hay líder tras ${1:-90}s" >&2; return 1
}

# psql como superusuario por socket Unix (peer) en un nodo dado
psql_nodo() { local n="$1"; shift; docker exec -i -u postgres "$n" psql -X -v ON_ERROR_STOP=1 "$@"; }

# Hora en el reloj del contenedor cliente (el mismo que usa el generador de carga)
t_cliente() { docker exec cliente date +%s.%N; }
