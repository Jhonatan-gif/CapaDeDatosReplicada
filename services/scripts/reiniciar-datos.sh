#!/usr/bin/env bash
# Deja la prueba en cero: vacía las tablas de negocio de los servicios y las colas.
# Solo para el laboratorio (no se usa en producción).
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."
docker compose stop pedidos orquestador rastreo facturacion notificaciones >/dev/null 2>&1
LIDER=$(for n in pg1 pg2 pg3; do docker exec "$n" curl -s -o /dev/null -w "%{http_code} $n\n" http://localhost:8008/primary 2>/dev/null; done | awk '$1==200{print $2}')
docker exec -u postgres "$LIDER" psql -d logiandes -q -c "
  TRUNCATE pedidos.pedidos, pedidos.outbox, pedidos.mensajes_procesados, pedidos.mensajes_duplicados,
           orquestador.sagas, orquestador.saga_transiciones, orquestador.outbox, orquestador.mensajes_procesados, orquestador.mensajes_duplicados,
           rastreo.asignaciones, rastreo.seguimientos, rastreo.outbox, rastreo.mensajes_procesados, rastreo.mensajes_duplicados,
           facturacion.facturas, facturacion.outbox, facturacion.mensajes_procesados, facturacion.mensajes_duplicados,
           notificaciones.notificaciones, notificaciones.outbox, notificaciones.mensajes_procesados, notificaciones.mensajes_duplicados
  RESTART IDENTITY;
  UPDATE rastreo.vehiculos SET asignados = 0;
  ALTER SEQUENCE facturacion.numero_factura RESTART;"
for q in $(docker exec rabbit1 rabbitmqctl list_queues -p logiandes name --silent); do
  docker exec rabbit1 rabbitmqctl purge_queue -p logiandes "$q" >/dev/null
done
docker compose up -d pedidos orquestador rastreo facturacion notificaciones >/dev/null 2>&1
echo "Datos y colas en cero (primario: $LIDER)"
