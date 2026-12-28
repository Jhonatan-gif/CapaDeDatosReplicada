#!/usr/bin/env bash
# Prepara los datos de prueba para una corrida de carga: «nueva jornada» de la flota.
# La simulación de la Tarea 5 asigna un cupo de vehículo por pedido (rastreo.vehiculos.asignados) y
# nunca lo libera (no existe el evento de entrega completada). Tras ~32 000 pedidos la flota de
# Quito, Guayaquil y Cuenca queda llena y TODAS las SAGA se cancelan por SIN_VEHICULO: facturación
# deja de recibir trabajo y la prueba deja de ser representativa (hallazgo de la Tarea 7).
# Este script marca como entregadas (LIBERADA) las asignaciones abiertas, pone los cupos en 0 y
# fija el cupo por vehículo en 8 000 para que ninguna corrida de 20-24 min agote la flota.
# Galápagos sigue sin vehículos a propósito: es el caso de compensación de la SAGA (Tarea 5).
set -euo pipefail
export MSYS_NO_PATHCONV=1
for n in pg1 pg2 pg3; do
  if [ "$(docker exec -u postgres $n psql -h /var/run/postgresql -Atc 'select not pg_is_in_recovery()' 2>/dev/null)" = t ]; then L=$n; fi
done
docker exec -u postgres "$L" psql -h /var/run/postgresql -d logiandes -v ON_ERROR_STOP=1 -Atc "
  BEGIN;
  UPDATE rastreo.asignaciones SET estado = 'LIBERADA' WHERE estado = 'ASIGNADA';
  UPDATE rastreo.vehiculos SET asignados = 0;
  -- Cupo por vehículo 8 000 (antes 4 000): la sostenida a 30 sol/s crea ~36 000 pedidos y con
  -- 4 000 llenaría Quito (2/6 de los pedidos, 3 vehículos) justo antes de terminar.
  UPDATE rastreo.vehiculos SET capacidad = 8000 WHERE capacidad < 8000;
  COMMIT;" >/dev/null
docker exec -u postgres "$L" psql -h /var/run/postgresql -d logiandes -Atc \
  "select 'flota: ' || string_agg(zona || ' ' || asignados_total || '/' || cap_total, ', ') from (select zona, sum(asignados) asignados_total, sum(capacidad) cap_total from rastreo.vehiculos group by zona order by zona) z"
