-- Tarea 5 · Verificación de la prueba de no pérdida de mensajes (Tabla 1).
-- Se ejecuta como superusuario en el primario: psql -d logiandes -f verificar.sql
\pset footer off
\echo '== 1. Pedidos registrados vs. eventos PedidoCreado publicados desde la outbox'
SELECT (SELECT count(*) FROM pedidos.pedidos)                                           AS pedidos_registrados,
       (SELECT count(*) FROM pedidos.outbox WHERE tipo = 'PedidoCreado' AND enviado_en IS NOT NULL) AS pedido_creado_publicados,
       (SELECT count(*) FROM pedidos.outbox WHERE enviado_en IS NULL)                  AS outbox_pedidos_pendientes,
       (SELECT count(*) FROM pedidos.outbox WHERE enviado_en IS NOT NULL)              AS outbox_pedidos_total_publicados;

\echo '== 2. Outbox de todos los servicios: filas, publicadas, pendientes y reenvíos (at-least-once)'
SELECT servicio, filas, publicadas, pendientes, publicaciones, publicaciones - publicadas AS reenvios
FROM (
  SELECT 'pedidos' servicio, count(*) filas, count(enviado_en) publicadas, count(*) - count(enviado_en) pendientes, sum(publicaciones) publicaciones FROM pedidos.outbox
  UNION ALL SELECT 'orquestador', count(*), count(enviado_en), count(*) - count(enviado_en), sum(publicaciones) FROM orquestador.outbox
  UNION ALL SELECT 'rastreo', count(*), count(enviado_en), count(*) - count(enviado_en), sum(publicaciones) FROM rastreo.outbox
  UNION ALL SELECT 'facturacion', count(*), count(enviado_en), count(*) - count(enviado_en), sum(publicaciones) FROM facturacion.outbox
) t;

\echo '== 3. Cada consumidor: mensajes esperados (publicados hacia él) vs. procesados y duplicados descartados'
WITH esperados AS (
  -- notificaciones: PedidoCreado/Confirmado/Cancelado
  SELECT 'notificaciones' consumidor, count(*) n FROM pedidos.outbox WHERE enviado_en IS NOT NULL
  UNION ALL
  -- rastreo: comandos AsignarVehiculo/LiberarVehiculo + evento PedidoConfirmado
  SELECT 'rastreo', (SELECT count(*) FROM orquestador.outbox WHERE routing_key = 'rastreo' AND enviado_en IS NOT NULL)
                  + (SELECT count(*) FROM pedidos.outbox WHERE tipo = 'PedidoConfirmado' AND enviado_en IS NOT NULL)
  UNION ALL
  SELECT 'facturacion', count(*) FROM orquestador.outbox WHERE routing_key = 'facturacion' AND enviado_en IS NOT NULL
  UNION ALL
  SELECT 'pedidos', count(*) FROM orquestador.outbox WHERE routing_key = 'pedidos' AND enviado_en IS NOT NULL
  UNION ALL
  -- orquestador: todos los eventos de pedidos, rastreo y facturación
  SELECT 'orquestador', (SELECT count(*) FROM pedidos.outbox WHERE enviado_en IS NOT NULL)
                      + (SELECT count(*) FROM rastreo.outbox WHERE enviado_en IS NOT NULL)
                      + (SELECT count(*) FROM facturacion.outbox WHERE enviado_en IS NOT NULL)
), procesados AS (
  SELECT 'notificaciones' consumidor, count(*) n FROM notificaciones.mensajes_procesados
  UNION ALL SELECT 'rastreo', count(*) FROM rastreo.mensajes_procesados
  UNION ALL SELECT 'facturacion', count(*) FROM facturacion.mensajes_procesados
  UNION ALL SELECT 'pedidos', count(*) FROM pedidos.mensajes_procesados
  UNION ALL SELECT 'orquestador', count(*) FROM orquestador.mensajes_procesados
), duplicados AS (
  SELECT 'notificaciones' consumidor, count(*) n FROM notificaciones.mensajes_duplicados
  UNION ALL SELECT 'rastreo', count(*) FROM rastreo.mensajes_duplicados
  UNION ALL SELECT 'facturacion', count(*) FROM facturacion.mensajes_duplicados
  UNION ALL SELECT 'pedidos', count(*) FROM pedidos.mensajes_duplicados
  UNION ALL SELECT 'orquestador', count(*) FROM orquestador.mensajes_duplicados
)
SELECT e.consumidor, e.n AS esperados, p.n AS procesados, e.n - p.n AS diferencia, d.n AS duplicados_descartados
FROM esperados e JOIN procesados p USING (consumidor) JOIN duplicados d USING (consumidor)
ORDER BY 1;

\echo '== 4. Mensajes que facturación NO procesó (deben ser exactamente los de su DLQ)'
SELECT s.datos->>'cliente' AS cliente, count(*) AS emitir_factura_sin_procesar
FROM orquestador.outbox o JOIN orquestador.sagas s ON s.pedido_id = o.pedido_id
WHERE o.tipo = 'EmitirFactura' AND o.enviado_en IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM facturacion.mensajes_procesados m WHERE m.message_id = o.message_id)
GROUP BY 1 ORDER BY 1;

\echo '== 5. Efectos duplicados (todos deben ser 0)'
SELECT (SELECT count(*) FROM (SELECT pedido_id FROM facturacion.facturas GROUP BY 1 HAVING count(*) > 1) x) AS facturas_duplicadas,
       (SELECT count(*) FROM (SELECT pedido_id, plantilla FROM notificaciones.notificaciones GROUP BY 1,2 HAVING count(*) > 1) x) AS notificaciones_duplicadas,
       (SELECT count(*) FROM (SELECT pedido_id FROM rastreo.asignaciones GROUP BY 1 HAVING count(*) > 1) x) AS asignaciones_duplicadas,
       (SELECT count(*) FROM (SELECT pedido_id FROM rastreo.seguimientos GROUP BY 1 HAVING count(*) > 1) x) AS seguimientos_duplicados,
       (SELECT count(*) FROM (SELECT saga_id FROM orquestador.saga_transiciones GROUP BY saga_id, hacia HAVING count(*) > 1) x) AS transiciones_repetidas;

\echo '== 6. Estado de las SAGA'
SELECT estado, count(*) FROM orquestador.sagas GROUP BY 1 ORDER BY 1;
SELECT count(*) AS sagas_no_finales FROM orquestador.sagas WHERE estado NOT IN ('CONFIRMADO','CANCELADO');
SELECT (SELECT count(*) FROM pedidos.pedidos) - (SELECT count(*) FROM orquestador.sagas) AS pedidos_sin_saga;

\echo '== 7. Compensaciones ejecutadas, por causa'
SELECT split_part(motivo, ':', 1) AS causa, compensaciones, count(*)
FROM orquestador.sagas WHERE estado = 'CANCELADO' GROUP BY 1, 2 ORDER BY 3 DESC;

\echo '== 8. Coherencia entre servicios (todas deben ser 0)'
SELECT
  (SELECT count(*) FROM orquestador.sagas s JOIN pedidos.pedidos p ON p.id = s.pedido_id
     WHERE s.estado IN ('CONFIRMADO','CANCELADO') AND p.estado <> s.estado)                  AS saga_y_pedido_distintos,
  (SELECT count(*) FROM rastreo.asignaciones a JOIN orquestador.sagas s ON s.pedido_id = a.pedido_id
     WHERE a.estado = 'ASIGNADA' AND s.estado = 'CANCELADO')                                 AS vehiculo_retenido_en_cancelado,
  (SELECT count(*) FROM facturacion.facturas f JOIN orquestador.sagas s ON s.pedido_id = f.pedido_id
     WHERE f.estado = 'EMITIDA' AND s.estado = 'CANCELADO')                                  AS factura_vigente_en_cancelado,
  (SELECT count(*) FROM orquestador.sagas s WHERE s.estado = 'CONFIRMADO'
     AND NOT EXISTS (SELECT 1 FROM facturacion.facturas f WHERE f.pedido_id = s.pedido_id AND f.estado = 'EMITIDA')) AS confirmado_sin_factura,
  (SELECT count(*) FROM orquestador.sagas s WHERE s.estado = 'CONFIRMADO'
     AND NOT EXISTS (SELECT 1 FROM rastreo.seguimientos r WHERE r.pedido_id = s.pedido_id))  AS confirmado_sin_seguimiento,
  (SELECT count(*) FROM rastreo.vehiculos v WHERE v.asignados <>
     (SELECT count(*) FROM rastreo.asignaciones a WHERE a.vehiculo_id = v.id AND a.estado = 'ASIGNADA')) AS contador_flota_incoherente;

\echo '== 9. Duración de las SAGA (s)'
SELECT estado, count(*), round(percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM terminada_en - iniciada_en))::numeric, 2) AS p50,
       round(percentile_cont(0.95) WITHIN GROUP (ORDER BY extract(epoch FROM terminada_en - iniciada_en))::numeric, 2) AS p95,
       round(max(extract(epoch FROM terminada_en - iniciada_en))::numeric, 1) AS max
FROM orquestador.sagas WHERE terminada_en IS NOT NULL GROUP BY 1;
