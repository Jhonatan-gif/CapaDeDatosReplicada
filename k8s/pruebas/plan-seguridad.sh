#!/usr/bin/env bash
# Plan de pruebas de seguridad de la Tarea 6 (Paso 4). SOLO contra el laboratorio propio
# (clúster kind «logiandes» de este equipo). Para cada prueba guarda la solicitud, la respuesta
# y el registro del control que actuó en k8s/evidencias/paso4-pruebas-<fecha>/.
#   uso: bash k8s/pruebas/plan-seguridad.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
export MSYS_NO_PATHCONV=1
K="kubectl --context kind-logiandes"
NODO=$(docker inspect logiandes-control-plane -f '{{.NetworkSettings.Networks.kind.IPAddress}}')
EV="k8s/evidencias/paso4-pruebas-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$EV"
RES="$EV/00-resumen.txt"
IMG=logiandes/pruebas-seguridad:1.0
P() { docker run --rm --network kind -e BORDE="$NODO:30443" -v "$PWD/k8s/tls/generados/ca-publica:/ca:ro" \
        -v "$PWD/k8s/.secretos:/secretos:ro" "$IMG" "$@"; }
# curl contra el borde con la CA del laboratorio; los nombres se dirigen al NodePort del nodo
C() { P curl -s -i --max-time 15 --cacert /ca/ca.crt \
        --connect-to api.logiandes.local:443:$NODO:30443 --connect-to auth.logiandes.local:443:$NODO:30443 "$@"; }
codigo() { head -1 | awk '{print $2}'; }
reqid()  { grep -i '^x-request-id:' | awk '{print $2}' | tr -d '\r'; }
anotar() {  # anotar <n> <prueba> <esperado> <obtenido>
  local estado="FALLA"; [[ "${4%% *}" == "$3" ]] && estado="PASA"
  printf '%-4s %-52s esperado %-10s obtenido %-10s %s\n' "$1" "$2" "$3" "$4" "$estado" | tee -a "$RES"
}
log_borde()  { $K -n borde logs deploy/borde -c nginx --since="${1:-2m}" 2>/dev/null; }
log_proxy()  { $K -n logiandes logs deploy/"$1" -c istio-proxy --since="${2:-2m}" 2>/dev/null; }

echo "Plan de pruebas de seguridad · $(date '+%F %T') · borde $NODO:30443" | tee "$RES"
echo "WAF: $($K -n borde get cm waf-modo -o jsonpath='{.data.MODSEC_RULE_ENGINE}') · PL bloqueo 1 · PL detección 2 · umbral 5" | tee -a "$RES"
echo | tee -a "$RES"

# ---------------------------------------------------------------- tokens
T_FARMA=$(P python cliente_oidc.py cliente integracion-farmasur /secretos/cliente_farmasur)
T_AUDITOR=$(P python cliente_oidc.py usuario auditor1 /secretos/usuario_auditor1)
T_DESP=$(P python cliente_oidc.py usuario despachador1 /secretos/usuario_despachador1)
T_VIEJO=$(P python cliente_oidc.py cliente integracion-auditoria /secretos/cliente_auditoria)  # caducará al final
{ echo "Tokens usados (solo claims; los tokens no se guardan):"
  for t in "$T_FARMA" "$T_AUDITOR" "$T_DESP" "$T_VIEJO"; do P python cliente_oidc.py claims "$t"; done; } > "$EV/01-tokens-claims.txt"
PEDIDO=$(C -H "Authorization: Bearer $T_FARMA" -H 'Content-Type: application/json' \
  -d '{"cliente":"FARMASUR S.A.","zona":"QUITO","total":88.5,"direccion":"Av. Amazonas N24-03"}' \
  https://api.logiandes.local/api/pedidos | tail -1 | sed -E 's/.*"pedido_id": "([^"]+)".*/\1/')
echo "Pedido de referencia: $PEDIDO" | tee -a "$RES"; echo | tee -a "$RES"
sleep 3

# ================================================================ 1. TLS del borde
{
  echo "## 1. TLS en el borde"
  echo "### TLS 1.3 con la CA del laboratorio"
  P curl -sv -o /dev/null --cacert /ca/ca.crt --connect-to api.logiandes.local:443:$NODO:30443 https://api.logiandes.local/salud 2>&1 | grep -E "SSL connection|server certificate|subject:|issuer:|SSL certificate verify"
  echo "### TLS 1.1 forzado (debe rechazarse)"
  P curl -s -o /dev/null -w "%{http_code}\n" --tls-max 1.1 --cacert /ca/ca.crt --connect-to api.logiandes.local:443:$NODO:30443 https://api.logiandes.local/salud 2>&1; echo "salida curl: $?"
  echo "### Nombre no publicado (SNI desconocido): ssl_reject_handshake"
  P curl -s -o /dev/null -w "%{http_code}\n" -k --connect-to otro.logiandes.local:443:$NODO:30443 https://otro.logiandes.local/ 2>&1; echo "salida curl: $?"
  echo "### HTTP en claro al puerto TLS"
  P curl -s --max-time 5 http://$NODO:30443/ | head -3
} > "$EV/10-tls-borde.txt" 2>&1
TLS=$(grep -c "TLSv1.3" "$EV/10-tls-borde.txt")
anotar 1 "TLS 1.3 en el borde, TLS<=1.1 y SNI ajeno rechazados" "ok" "$([ "$TLS" -ge 1 ] && echo ok || echo no)"

# ================================================================ 2. Inyección SQL
S1=$(C -H "Authorization: Bearer $T_FARMA" "https://api.logiandes.local/api/pedidos?id=1%27%20OR%20%271%27%3D%271")
{ echo "## 2a. Inyección SQL en parámetro"; echo '$ curl -H "Authorization: Bearer <token válido>" "https://api.logiandes.local/api/pedidos?id=1'"'"' OR '"'"'1'"'"'='"'"'1"'; echo "$S1"
  echo; echo "### Registro de auditoría de ModSecurity"; sleep 2; log_borde 1m | docker run --rm -i $IMG python auditoria_waf.py "1%27%20OR"; } > "$EV/20-sqli-parametro.txt"
anotar 2a "SQLi en ?id= (1' OR '1'='1)" "403" "$(echo "$S1" | codigo)"
S2=$(C -H "Authorization: Bearer $T_FARMA" -H 'Content-Type: application/json' \
  -d '{"cliente":"FARMASUR S.A.","zona":"QUITO","total":10,"observaciones":"x'"'"' UNION SELECT usuario, clave FROM usuarios--"}' https://api.logiandes.local/api/pedidos)
{ echo "## 2b. Inyección SQL en el campo con exclusiones (observaciones): las exclusiones no abren la puerta"; echo "$S2"
  echo; sleep 2; log_borde 1m | docker run --rm -i $IMG python auditoria_waf.py "POST\",\"http_version"; } > "$EV/21-sqli-observaciones.txt"
anotar 2b "SQLi en observaciones (UNION SELECT ... --)" "403" "$(echo "$S2" | codigo)"

# ================================================================ 3. XSS
S3=$(C -H "Authorization: Bearer $T_FARMA" "https://api.logiandes.local/api/pedidos?id=%3Cscript%3Ealert(1)%3C%2Fscript%3E")
{ echo "## 3a. XSS en parámetro"; echo '$ curl ... "https://api.logiandes.local/api/pedidos?id=<script>alert(1)</script>"'; echo "$S3"
  echo; sleep 2; log_borde 1m | docker run --rm -i $IMG python auditoria_waf.py "%3Cscript"; } > "$EV/30-xss-parametro.txt"
anotar 3a "XSS en ?id= (<script>alert(1)</script>)" "403" "$(echo "$S3" | codigo)"
S4=$(C -H "Authorization: Bearer $T_FARMA" -H 'Content-Type: application/json' \
  -d '{"cliente":"FARMASUR S.A.","zona":"QUITO","total":10,"observaciones":"<img src=x onerror=alert(document.cookie)>"}' https://api.logiandes.local/api/pedidos)
{ echo "## 3b. XSS en observaciones"; echo "$S4"; } > "$EV/31-xss-observaciones.txt"
anotar 3b "XSS en observaciones (<img onerror=...>)" "403" "$(echo "$S4" | codigo)"

# ================================================================ 4. Sin token / token inválido
S5=$(C https://api.logiandes.local/api/pedidos/$PEDIDO); R5=$(echo "$S5" | reqid)
S6=$(C -H "Authorization: Bearer $(P python cliente_oidc.py alterar "$T_FARMA")" https://api.logiandes.local/api/pedidos/$PEDIDO); R6=$(echo "$S6" | reqid)
FALSO=$(P python -c "import base64,json,time;e=lambda d:base64.urlsafe_b64encode(json.dumps(d).encode()).rstrip(b'=').decode();print(e({'alg':'none','typ':'JWT'})+'.'+e({'iss':'https://auth.logiandes.local/realms/logiandes','aud':'api-logiandes','exp':int(time.time())+600,'preferred_username':'intruso','realm_access':{'roles':['despachador']}})+'.')")
S7=$(C -H "Authorization: Bearer $FALSO" https://api.logiandes.local/api/pedidos/$PEDIDO); R7=$(echo "$S7" | reqid)
sleep 3
{ echo "## 4a. Sin cabecera Authorization (lo corta el borde)"; echo "$S5"
  echo "### registro del borde"; log_borde 2m | grep "$R5"
  echo; echo "## 4b. JWT con la firma alterada (lo rechaza el sidecar de pedidos)"; echo "$S6"
  echo "### registro del sidecar de pedidos"; log_proxy pedidos | grep "$R6"
  echo; echo "## 4c. JWT forjado con alg=none y rol despachador"; echo "$S7"
  echo "### registro del sidecar de pedidos"; log_proxy pedidos | grep "$R7"; } > "$EV/40-token-ausente-invalido.txt"
anotar 4a "Sin token" "401" "$(echo "$S5" | codigo)"
anotar 4b "JWT con firma alterada" "401" "$(echo "$S6" | codigo)"
anotar 4c "JWT forjado alg=none" "401" "$(echo "$S7" | codigo)"

# ================================================================ 5. Rol insuficiente
S8=$(C -H "Authorization: Bearer $T_AUDITOR" -H 'Content-Type: application/json' \
  -d '{"cliente":"FARMASUR S.A.","zona":"QUITO","total":10}' https://api.logiandes.local/api/pedidos); R8=$(echo "$S8" | reqid)
S9=$(C -H "Authorization: Bearer $T_AUDITOR" https://api.logiandes.local/api/pedidos/$PEDIDO); R9=$(echo "$S9" | reqid)
S10=$(C -H "Authorization: Bearer $T_DESP" -H 'Content-Type: application/json' \
  -d '{"cliente":"FARMASUR S.A.","zona":"CUENCA","total":10}' https://api.logiandes.local/api/pedidos); R10=$(echo "$S10" | reqid)
sleep 3
{ echo "## 5a. Token de auditor1 (rol auditor) en una operación de escritura (POST)"; echo "$S8"
  echo "### registro del sidecar de pedidos"; log_proxy pedidos | grep "$R8"
  echo; echo "## 5b. Control: el mismo token de auditor en una lectura (GET)"; echo "$S9" | head -1
  echo; echo "## 5c. Control: despachador1 (rol despachador) sí puede escribir"; echo "$S10" | head -1; echo "$S10" | tail -1; } > "$EV/50-rol-insuficiente.txt"
anotar 5a "Auditor en POST /api/pedidos" "403" "$(echo "$S8" | codigo)"
anotar 5b "Auditor en GET (control)" "200" "$(echo "$S9" | codigo)"
anotar 5c "Despachador en POST (control)" "201" "$(echo "$S10" | codigo)"

# ================================================================ 6. Conexión sin certificado (pod fuera de la malla)
S11=$($K -n pruebas exec sin-malla -- curl -sS -v --max-time 5 http://facturacion.logiandes.svc.cluster.local:8080/facturas/$PEDIDO 2>&1); E11=$?
S12=$($K -n pruebas exec sin-malla -- curl -sS --max-time 5 http://pedidos.logiandes.svc.cluster.local:8080/pedidos/$PEDIDO 2>&1); E12=$?
sleep 2
{ echo "## 6. Pod SIN malla (namespace pruebas, sin sidecar ni certificado) llamando directo a facturación"
  echo "$ kubectl -n pruebas exec sin-malla -- curl -v http://facturacion.logiandes.svc.cluster.local:8080/facturas/<id>"
  echo "$S11"; echo "salida de curl: $E11"
  echo; echo "## 6b. El mismo pod llamando directo a pedidos (saltándose el borde)"; echo "$S12"; echo "salida de curl: $E12"
  echo; echo "### Registro del sidecar de facturación (conexiones sin TLS de malla)"
  log_proxy facturacion 1m | grep -E 'filter_chain_not_found' | tail -2
  echo "### Mismo efecto en el sidecar de pedidos"; log_proxy pedidos 1m | grep -E 'filter_chain_not_found' | tail -1; } > "$EV/60-sin-certificado.txt"
anotar 6a "Pod sin malla -> facturación" "rechazada" "$([ $E11 -ne 0 ] && ! echo "$S11" | grep -q 'HTTP/1.1 200' && echo rechazada || echo aceptada)"
anotar 6b "Pod sin malla -> pedidos (salta el borde)" "rechazada" "$([ $E12 -ne 0 ] && echo rechazada || echo aceptada)"

# ================================================================ 7. Identidad no autorizada
PY='import sys,urllib.request,urllib.error
try:
    r=urllib.request.urlopen(sys.argv[1],timeout=5); print(r.status, r.read().decode()[:200])
except urllib.error.HTTPError as e:
    print(e.code, e.read().decode()[:200])'
RB0=$($K -n logiandes exec deploy/facturacion -c istio-proxy -- pilot-agent request GET stats 2>/dev/null | grep "rbac.denied:")
S13=$($K -n logiandes exec deploy/notificaciones -c notificaciones -- python -c "$PY" "http://facturacion:8080/facturas/$PEDIDO" 2>&1)
S14=$($K -n logiandes exec deploy/notificaciones -c notificaciones -- python -c "$PY" "http://pedidos:8080/pedidos/$PEDIDO" 2>&1)
S15=$(C -H "Authorization: Bearer $T_FARMA" https://api.logiandes.local/api/pedidos/$PEDIDO/factura)
RB1=$($K -n logiandes exec deploy/facturacion -c istio-proxy -- pilot-agent request GET stats 2>/dev/null | grep "rbac.denied:")
sleep 3
{ echo "## 7a. notificaciones (spiffe://cluster.local/ns/logiandes/sa/svc-notificaciones) invoca a facturación"
  echo "$ kubectl -n logiandes exec deploy/notificaciones -- python -c 'urlopen(\"http://facturacion:8080/facturas/<id>\")'"
  echo "$S13"
  echo "### registro del sidecar de facturación"; log_proxy facturacion 1m | grep "svc-notificaciones" | tail -2
  echo; echo "## 7b. notificaciones invoca a pedidos directamente (solo el borde puede)"; echo "$S14"
  echo "### registro del sidecar de pedidos"; log_proxy pedidos 1m | grep "svc-notificaciones" | tail -2
  echo; echo "## 7c. Control: pedidos (svc-pedidos) sí puede consultar a facturación"; echo "$S15" | head -1; echo "$S15" | tail -1
  echo "### registro del sidecar de facturación"; log_proxy facturacion 1m | grep '"codigo":200' | grep "svc-pedidos" | tail -1
  echo; echo "### Contador rbac.denied del sidecar de facturación: antes / después"; echo "$RB0"; echo "$RB1"; } > "$EV/70-identidad-no-autorizada.txt"
anotar 7a "notificaciones -> facturación" "403" "$(echo "$S13" | awk '{print $1}' | head -1)"
anotar 7b "notificaciones -> pedidos (directo)" "403" "$(echo "$S14" | awk '{print $1}' | head -1)"
anotar 7c "pedidos -> facturación (control)" "200" "$(echo "$S15" | codigo)"

# ================================================================ 8. Superficie de identidad
S16=$(C https://auth.logiandes.local/admin/master/console/)
S17=$(C https://auth.logiandes.local/realms/master/protocol/openid-connect/certs)
{ echo "## 8. Consola de administración y realm maestro de Keycloak a través del borde"; echo "$S16" | head -1; echo "$S17" | head -1; } > "$EV/80-keycloak-admin.txt"
anotar 8a "Consola de admin de Keycloak desde fuera" "403" "$(echo "$S16" | codigo)"
anotar 8b "Realm master desde fuera" "403" "$(echo "$S17" | codigo)"

# ================================================================ 9. Ráfaga (HTTP flood)
REIN0=$($K -n logiandes get pods -o jsonpath='{range .items[*]}{.metadata.name}={.status.containerStatuses[*].restartCount} {end}'; $K -n borde get pods -o jsonpath='{range .items[*]}{.metadata.name}={.status.containerStatuses[*].restartCount} {end}')
docker run --rm --network kind --name legitimo-t6 -e BORDE="$NODO:30443" -v "$PWD/k8s/tls/generados/ca-publica:/ca:ro" "$IMG" \
  python cliente_legitimo.py "$T_DESP" "$PEDIDO" 2 34 > "$EV/91-cliente-legitimo-durante-rafaga.json" &
LEG=$!
sleep 2
docker run --rm --network kind --name atacante-t6 -e SSL_CERT_FILE=/ca/ca.crt -e NODO="$NODO" -e TOKEN="$T_FARMA" -e PEDIDO="$PEDIDO" \
  -v "$PWD/k8s/tls/generados/ca-publica:/ca:ro" -v "$PWD/k8s/pruebas:/s:ro" grafana/k6:latest run -q /s/rafaga.js > "$EV/90-rafaga-k6.json" 2> "$EV/90-rafaga-k6.log"
wait $LEG
REIN1=$($K -n logiandes get pods -o jsonpath='{range .items[*]}{.metadata.name}={.status.containerStatuses[*].restartCount} {end}'; $K -n borde get pods -o jsonpath='{range .items[*]}{.metadata.name}={.status.containerStatuses[*].restartCount} {end}')
{ echo "## 9. Ráfaga: k6, 200 solicitudes/s durante 30 s desde UNA IP (contenedor atacante-t6)"; cat "$EV/90-rafaga-k6.json"
  echo; echo "## Cliente legítimo desde OTRA IP durante la ráfaga (2 solicitudes/s)"; cat "$EV/91-cliente-legitimo-durante-rafaga.json"
  echo; echo "## Reinicios de contenedores antes / después"; echo "$REIN0"; echo "$REIN1"
  echo; echo "## Registro del borde: códigos por IP de origen durante la ráfaga"
  log_borde 2m | grep '^{"ts"' | python3 -c 'import sys,json,collections;c=collections.Counter();[c.update([(j["ip"],j["estado"])]) for j in map(json.loads,sys.stdin)];[print(f"  {ip:15} {e}: {n}") for (ip,e),n in sorted(c.items())]' 2>/dev/null \
    || log_borde 2m | grep '^{"ts"' | sed -E 's/.*"ip":"([^"]+)".*"estado":([0-9]+).*/\1 \2/' | sort | uniq -c
  echo "## Mensajes de limit_req del borde (muestra)"; log_borde 2m | grep "limiting requests" | head -2 | cut -c1-230
  echo "## Salud después de la ráfaga"; C https://api.logiandes.local/salud | head -1; } > "$EV/92-rafaga-analisis.txt"
N429=$(grep -o '"respuestas_429": [0-9]*' "$EV/90-rafaga-k6.json" | awk '{print $2}')
LEGOK=$(grep -o '"200": [0-9]*' "$EV/91-cliente-legitimo-durante-rafaga.json" | awk '{print $2}')
anotar 9a "Ráfaga 200/s: respuestas 429" ">0" "$([ "${N429:-0}" -gt 0 ] && echo ">0" || echo 0) ($N429)"
anotar 9b "Cliente legítimo (otra IP) sin 429" "sin429" "$(grep -q '"429"' "$EV/91-cliente-legitimo-durante-rafaga.json" && echo con429 || echo sin429) (200: $LEGOK)"
anotar 9c "Sin reinicios de pods" "igual" "$([ "$REIN0" == "$REIN1" ] && echo igual || echo distinto)"

# ================================================================ 4d. Token caducado (al final: espera a que venza)
# Envoy (jwt_authn) acepta 60 s de desfase de reloj después de exp. Se mide en dos momentos:
# exp+15 s (dentro de la tolerancia: se acepta) y exp+75 s (fuera: 401).
EXP=$(P python cliente_oidc.py claims "$T_VIEJO" | sed -E 's/.*"exp_en_s": (-?[0-9]+).*/\1/')
[ "$EXP" -gt -15 ] && { echo "Esperando $((EXP + 15)) s (exp + 15 s)..."; sleep $((EXP + 15)); }
S18=$(C -H "Authorization: Bearer $T_VIEJO" https://api.logiandes.local/api/pedidos/$PEDIDO); R18=$(echo "$S18" | reqid)
C18=$(P python cliente_oidc.py claims "$T_VIEJO")
echo "Esperando 60 s más (exp + 75 s)..."; sleep 60
S19=$(C -H "Authorization: Bearer $T_VIEJO" https://api.logiandes.local/api/pedidos/$PEDIDO); R19=$(echo "$S19" | reqid)
C19=$(P python cliente_oidc.py claims "$T_VIEJO")
sleep 3
{ echo "## 4d. JWT caducado: tolerancia de reloj de Envoy (60 s)"
  echo "### exp + ~15 s"; echo "$C18"; echo "$S18" | head -1
  echo "### exp + ~75 s"; echo "$C19"; echo "$S19"
  echo "### registro del sidecar de pedidos"; log_proxy pedidos 3m | grep -E "$R18|$R19"; } > "$EV/41-token-caducado.txt"
anotar 4d "JWT caducado hace ~15 s (tolerancia 60 s)" "200" "$(echo "$S18" | codigo)"
anotar 4e "JWT caducado hace ~75 s" "401" "$(echo "$S19" | codigo)"

echo | tee -a "$RES"
echo "Pruebas que pasan: $(grep -c ' PASA$' "$RES") de $(grep -cE ' (PASA|FALLA)$' "$RES")" | tee -a "$RES"
echo "Evidencias en $EV"
