#!/usr/bin/env bash
# Evidencias del endurecimiento de SSH y del mínimo privilegio (Paso 2 y 3).
# Requiere haber agregado `tofu output -raw ssh_config` a ~/.ssh/config.
set -u
DIR="infra/envs/dev"
OUT="evidencias/ssh-$(date +%Y%m%d-%H%M%S).txt"; mkdir -p evidencias
B="$(tofu -chdir="$DIR" output -raw bastion_ip)"
N="$(tofu -chdir="$DIR" output -json nodos_app | python3 -c 'import json,sys; print(sorted(json.load(sys.stdin))[0])')"
NIP="$(tofu -chdir="$DIR" output -json nodos_app | python3 -c "import json,sys; print(json.load(sys.stdin)['$N']['ip'])")"
LB="$(tofu -chdir="$DIR" output -raw lb_direccion)"
paso() { printf '\n===== %s =====\n$ %s\n' "$1" "$2"; eval "$2" 2>&1; echo "[código de salida: $?]"; }
{
paso "1. Acceso por contraseña al bastión (debe fallar)" \
  "ssh -o BatchMode=no -o PreferredAuthentications=password,keyboard-interactive -o PubkeyAuthentication=no -o ConnectTimeout=5 -o NumberOfPasswordPrompts=1 deploy@$B true < /dev/null"
paso "2. Acceso como root con la llave válida (debe fallar)" \
  "ssh -i ~/.ssh/logiandes_ed25519 -o IdentitiesOnly=yes -o ConnectTimeout=5 root@$B true"
paso "3. Acceso por llave como deploy (debe funcionar)" \
  "ssh logiandes-bastion 'hostname; id'"
paso "4. Nodo de app vía ProxyJump (debe funcionar)" \
  "ssh $N 'hostname; sudo sshd -T | grep -Ei \"^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin|pubkeyauthentication|allowusers|allowtcpforwarding) \"'"
paso "5. SSH directo a la IP privada del nodo sin bastión (debe fallar: no enrutable)" \
  "ssh -o ConnectTimeout=5 deploy@$NIP true"
paso "6. SSH al balanceador desde Internet (debe fallar: puerto 22 no permitido)" \
  "ssh -o ConnectTimeout=5 deploy@$LB true"
paso "7. Puerto 8080 de un nodo desde el bastión (debe fallar: solo el LB puede)" \
  "ssh logiandes-bastion 'curl -s -m 3 http://$NIP:8080/healthz'"
paso "8. Salida a Internet desde un nodo (debe fallar: sin NAT ni ruta por defecto)" \
  "ssh $N 'curl -s -m 5 -o /dev/null -w %{http_code} https://example.com'"
paso "9. Estado del balanceador HAProxy (/stats en CSV)" \
  "ssh -J logiandes-bastion deploy@\$(tofu -chdir=$DIR output -raw haproxy_ip_privada) \"curl -s 'http://127.0.0.1:8404/stats;csv' | cut -d, -f1,2,18,37 | grep -v FRONTEND\""
} | tee "$OUT"
echo "Evidencias en $OUT"
