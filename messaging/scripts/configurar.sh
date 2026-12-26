#!/usr/bin/env bash
# Configura el clúster ya levantado: espera a los 3 nodos, importa la topología
# (definiciones/topologia.json) y crea un usuario por servicio con los permisos
# de definiciones/permisos.json. Las contraseñas se leen de .secretos/ y se pasan
# por stdin (no aparecen en la línea de órdenes ni en el historial). Idempotente.
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
ctl() { docker exec -i rabbit1 rabbitmqctl "$@"; }

echo "== Esperando a que los tres nodos formen el clúster"
for i in $(seq 1 60); do
  n=$(docker exec rabbit1 rabbitmqctl cluster_status --formatter json 2>/dev/null \
      | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{console.log(JSON.parse(s).running_nodes.length)}catch(e){console.log(0)}})')
  [ "$n" = "3" ] && break
  sleep 5
done
[ "$n" = "3" ] || { echo "El clúster no tiene 3 nodos en ejecución"; exit 1; }
echo "   nodos en ejecución: $n"

echo "== Importando la topología (exchanges, colas de quórum, bindings, políticas)"
ctl import_definitions /etc/rabbitmq/definiciones/topologia.json

echo "== Usuarios por servicio"
VH=$(node -e 'console.log(require("./definiciones/permisos.json").vhost)')
node -e '
const p=require("./definiciones/permisos.json");
for (const [u,c] of Object.entries(p.usuarios))
  console.log([u,c.configure,c.write,c.read,c.topic_write,c.etiquetas||""].join("\t"));
' | while IFS=$'\t' read -r u conf wr rd tw tags; do
  if ctl list_users --silent </dev/null | cut -f1 | grep -qx "$u"; then
    ctl change_password "$u" < ".secretos/$u" >/dev/null
  else
    ctl add_user "$u" < ".secretos/$u" >/dev/null
  fi
  ctl set_user_tags "$u" $tags </dev/null >/dev/null
  ctl set_permissions -p "$VH" "$u" "$conf" "$wr" "$rd" </dev/null >/dev/null
  ctl set_topic_permissions -p "$VH" "$u" logiandes.eventos "$tw" "^$" </dev/null >/dev/null
  echo "   $u  configure=$conf  write=$wr  read=$rd  topic_write=$tw ${tags:+tags=$tags}"
done
ctl delete_user guest </dev/null >/dev/null 2>&1 || true

echo "== Estado"
ctl list_queues -p "$VH" name type members --silent </dev/null | head -5
echo "   colas: $(ctl list_queues -p "$VH" name --silent </dev/null | wc -l)"
