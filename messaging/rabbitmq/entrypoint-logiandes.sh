#!/bin/bash
set -euo pipefail

# 1. Cookie de Erlang (secreto compartido de la distribución entre nodos)
install -o rabbitmq -g rabbitmq -m 400 /run/secrets/erlang_cookie /var/lib/rabbitmq/.erlang.cookie

# 2. Certificados TLS del nodo (AMQPS, HTTPS de gestión, métricas y distribución)
install -d -o rabbitmq -g rabbitmq -m 700 /etc/rabbitmq/certs
install -o rabbitmq -g rabbitmq -m 644 /certs-src/ca.crt   /etc/rabbitmq/certs/ca.crt
install -o rabbitmq -g rabbitmq -m 644 /certs-src/nodo.crt /etc/rabbitmq/certs/nodo.crt
install -o rabbitmq -g rabbitmq -m 600 /certs-src/nodo.key /etc/rabbitmq/certs/nodo.key

# 3. Administrador inicial: solo se usa la primera vez que arranca un nodo vacío
{
  echo "default_user = admin-logiandes"
  echo "default_pass = $(cat /run/secrets/rabbit_admin)"
  echo "default_vhost = logiandes"
  echo "default_user_tags.administrator = true"
  echo "default_permissions.configure = .*"
  echo "default_permissions.read = .*"
  echo "default_permissions.write = .*"
} > /etc/rabbitmq/conf.d/90-admin.conf
chown rabbitmq:rabbitmq /etc/rabbitmq/conf.d/90-admin.conf
chmod 600 /etc/rabbitmq/conf.d/90-admin.conf

exec docker-entrypoint.sh "$@"
