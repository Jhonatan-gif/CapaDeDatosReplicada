#!/usr/bin/env bash
# Monitor de disponibilidad: consulta el balanceador cada segundo y registra
# hora, código HTTP, tiempo de respuesta y nodo que atiende (cabecera X-Nodo).
# Uso: LB=$(tofu -chdir=infra/envs/dev output -raw lb_direccion) ./monitor.sh [archivo.log]
set -u
: "${LB:?Defina LB con la dirección del balanceador}"
LOG="${1:-evidencia-failover.log}"
echo "# inicio $(date -Is) LB=$LB" | tee -a "$LOG"
echo "# hora codigo tiempo_s nodo" | tee -a "$LOG"
while true; do
  t="$(date +%T.%3N)"
  out="$(curl -s -m 2 -o /dev/null -D - -w 'CODE %{http_code} %{time_total}\n' "http://$LB/" 2>/dev/null)"
  code="$(awk '/^CODE/{print $2}' <<<"$out")"; code="${code:-000}"
  tt="$(awk '/^CODE/{print $3}' <<<"$out")"; tt="${tt:-2.000}"
  nodo="$(grep -io '^x-nodo: *nodo-[a-z0-9-]*' <<<"$out" | grep -o 'nodo-[a-z0-9-]*')"
  printf '%s %s %ss %s\n' "$t" "$code" "$tt" "${nodo:-sin-respuesta}" | tee -a "$LOG"
  sleep 1
done
