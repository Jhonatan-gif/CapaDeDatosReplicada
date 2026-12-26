#!/usr/bin/env bash
# Paso 1 · Evidencia del clúster de tres nodos, colas de quórum, TLS y usuarios.
set -uo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
EV="evidencias/paso1-cluster-tls-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$EV"
OUT="$EV/salida.txt"
sec() { echo; echo "## $*"; }
ctl() { docker exec rabbit1 rabbitmqctl "$@" 2>&1; }
# cliente openssl efímero en la red de mensajería, con la CA pública montada
ossl() { docker run --rm -i --network logiandes_red_mensajeria -v "$(pwd -W)/tls/generados/ca-publica:/ca:ro" \
           --entrypoint sh logiandes/almacen-cli:1.0 -c "$1" 2>&1; }
{
echo "# Evidencia Paso 1 · $(date '+%Y-%m-%d %H:%M:%S %Z')"
sec "Versión y estado del clúster"
ctl version
ctl cluster_status --formatter json | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(JSON.stringify({nodos_disco:j.disk_nodes,en_ejecucion:j.running_nodes,particiones:j.partitions,alarmas:j.alarms,nombre:j.cluster_name},null,1))})'
sec "Colas: tipo, réplicas (members) y líder — todas de quórum con 3 réplicas"
ctl list_queues -p logiandes name type leader members --silent
echo "Colas que NO son de quórum: $(ctl list_queues -p logiandes name type --silent | awk '$2!="quorum"' | wc -l)"
echo "Colas con menos de 3 réplicas: $(ctl list_queues -p logiandes name members --silent | awk -F'[][]' '{n=split($2,a,","); if(n<3)print}' | wc -l)"
sec "Políticas aplicadas (delivery-limit, dead-letter at-least-once)"
ctl list_policies -p logiandes --silent
sec "Exchanges y número de bindings"
ctl list_exchanges -p logiandes name type --silent | grep logiandes
echo "bindings: $(ctl list_bindings -p logiandes --silent | wc -l)"
sec "Listeners de cada nodo (solo TLS; sin 5672 ni 15672 ni 15692 en claro)"
for n in rabbit1 rabbit2 rabbit3; do echo "[$n]"; docker exec $n rabbitmq-diagnostics -q listeners 2>&1; done
sec "AMQPS 5671: negociación TLS y verificación del certificado con la CA propia"
for n in rabbit1 rabbit2 rabbit3; do
  ossl "echo | openssl s_client -connect $n:5671 -servername $n -CAfile /ca/ca.crt -verify_return_error 2>&1 | grep -E 'Protocol|Cipher is|Verify return code|subject=' | sort -u"
done
sec "Puertos en claro rechazados (5672 AMQP, 15672 HTTP, 15692 métricas)"
for p in 5672 15672 15692; do
  ossl "nc -z -w 3 rabbit1 $p && echo 'puerto $p ABIERTO' || echo 'puerto $p cerrado (conexión rechazada)'"
done
sec "Distribución Erlang (25672) sobre TLS con autenticación mutua"
ctl eval 'io:format("~p~n", [init:get_argument(proto_dist)]).'
ossl "echo | openssl s_client -connect rabbit2:25672 -CAfile /ca/ca.crt 2>&1 | grep -E 'Protocol|Cipher is|alert|subject=' | head -5"
echo "(sin certificado de cliente el nodo corta el handshake: fail_if_no_peer_cert=true)"
sec "API de gestión por HTTPS (15671) — solo administrador"
ossl "curl -s -o /dev/null -w 'HTTPS 15671 sin credenciales -> %{http_code}\n' --cacert /ca/ca.crt https://rabbit1:15671/api/overview"
sec "Usuarios y permisos (un usuario por servicio; sin guest)"
ctl list_users --silent
ctl list_permissions -p logiandes --silent
ctl list_topic_permissions -p logiandes --silent
} > "$OUT"
cp definiciones/topologia.json definiciones/permisos.json "$EV/" 
echo "Evidencia en $EV"; cat "$OUT" | head -40
