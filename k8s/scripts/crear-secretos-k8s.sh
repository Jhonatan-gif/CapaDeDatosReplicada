#!/usr/bin/env bash
# Crea en el clúster los Secret y ConfigMap que los manifiestos referencian, a partir de
# los archivos locales ignorados por Git. Idempotente (apply). Nada de esto va al repositorio.
set -euo pipefail
cd "$(dirname "$0")/../.."
K="kubectl --context kind-logiandes"
aplicar() { "$@" --dry-run=client -o yaml | $K apply -f - >/dev/null; }
for s in pedidos orquestador rastreo facturacion notificaciones; do
  aplicar $K -n logiandes create secret generic "svc-$s" \
    --from-file=rabbit=messaging/.secretos/svc-$s --from-file=bd=services/.secretos/bd_$s
done
aplicar $K -n logiandes create configmap cas-externas \
  --from-file=rabbit-ca.crt=messaging/tls/generados/ca-publica/ca.crt --from-file=pg-ca.crt=data/tls/generados/ca.crt
aplicar $K -n logiandes create configmap catalogo-esquemas --from-file=messaging/catalogo/esquemas/
# Borde: certificado TLS de api/auth.logiandes.local y CA para verificar a Keycloak
aplicar $K -n borde create secret tls borde-tls --cert=k8s/tls/generados/borde/tls.crt --key=k8s/tls/generados/borde/tls.key
aplicar $K -n borde create configmap ca-laboratorio --from-file=ca.crt=k8s/tls/generados/ca-publica/ca.crt
# Identidad: TLS de Keycloak, CA del PostgreSQL y credenciales
aplicar $K -n identidad create secret tls keycloak-tls --cert=k8s/tls/generados/keycloak/tls.crt --key=k8s/tls/generados/keycloak/tls.key
aplicar $K -n identidad create configmap pg-ca --from-file=pg-ca.crt=data/tls/generados/ca.crt
aplicar $K -n identidad create secret generic keycloak-credenciales \
  --from-literal=KC_DB_USERNAME=keycloak \
  --from-file=KC_DB_PASSWORD=k8s/.secretos/keycloak_bd \
  --from-literal=KC_BOOTSTRAP_ADMIN_USERNAME=admin-logiandes \
  --from-file=KC_BOOTSTRAP_ADMIN_PASSWORD=k8s/.secretos/keycloak_admin \
  --from-file=CLIENTE_FARMASUR_SECRETO=k8s/.secretos/cliente_farmasur \
  --from-file=CLIENTE_AUDITORIA_SECRETO=k8s/.secretos/cliente_auditoria \
  --from-file=USUARIO_DESPACHADOR1=k8s/.secretos/usuario_despachador1 \
  --from-file=USUARIO_AUDITOR1=k8s/.secretos/usuario_auditor1 \
  --from-file=USUARIO_CLIENTE1=k8s/.secretos/usuario_cliente1

aplicar $K -n identidad create configmap realm-logiandes --from-file=realm-logiandes.json=k8s/identidad/realm-logiandes.json
echo "Secret y ConfigMap aplicados."
# Borde: configuración de Nginx y exclusiones del CRS (archivos del repositorio)
aplicar $K -n borde create configmap borde-conf \
  --from-file=default.conf.template=k8s/borde/nginx-borde.conf.template \
  --from-file=exclusiones-antes-crs.conf=k8s/borde/exclusiones-antes-crs.conf \
  --from-file=exclusiones-despues-crs.conf=k8s/borde/exclusiones-despues-crs.conf
