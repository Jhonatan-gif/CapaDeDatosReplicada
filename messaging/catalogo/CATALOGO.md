# Catálogo de eventos y comandos · flujo de pedido

Generado por `generar_catalogo.py`; no editar a mano. Cada mensaje viaja en un sobre común
(`tipo`, `version`, `id` = message_id AMQP, `saga_id`, `pedido_id`, `ocurrido_en`, `emisor`, `datos`)
y se valida contra `esquemas/<Tipo>.v<version>.json`. Un cambio incompatible crea una versión nueva
(`.v2`) con su propia clave de enrutamiento; los consumidores migran antes de retirar la v1.

| Mensaje | Clase | Versión | Productor | Exchange / clave | Consumidores | Campos de `datos` | Significado |
|---|---|---|---|---|---|---|---|
| PedidoCreado | evento | v1 | pedidos | `logiandes.eventos` / `pedidos.pedido_creado.v1` | orquestador, notificaciones | pedido_id, cliente, zona, total | Se registró un pedido (inicia la SAGA). |
| PedidoConfirmado | evento | v1 | pedidos | `logiandes.eventos` / `pedidos.pedido_confirmado.v1` | orquestador, rastreo, notificaciones | pedido_id | El pedido quedó confirmado (fin con éxito). |
| PedidoCancelado | evento | v1 | pedidos | `logiandes.eventos` / `pedidos.pedido_cancelado.v1` | orquestador, notificaciones | pedido_id, motivo | El pedido quedó cancelado (fin por compensación). |
| VehiculoAsignado | evento | v1 | rastreo | `logiandes.eventos` / `rastreo.vehiculo_asignado.v1` | orquestador | pedido_id, vehiculo_id | Se reservó capacidad de un vehículo para el pedido. |
| VehiculoNoDisponible | evento | v1 | rastreo | `logiandes.eventos` / `rastreo.vehiculo_no_disponible.v1` | orquestador | pedido_id, zona | Fallo de negocio: no hay vehículo en la zona. |
| VehiculoLiberado | evento | v1 | rastreo | `logiandes.eventos` / `rastreo.vehiculo_liberado.v1` | orquestador | pedido_id | Compensación aplicada: se liberó la reserva del vehículo. |
| FacturaEmitida | evento | v1 | facturacion | `logiandes.eventos` / `facturacion.factura_emitida.v1` | orquestador | pedido_id, numero, total | Se emitió la factura electrónica del pedido. |
| FacturaRechazada | evento | v1 | facturacion | `logiandes.eventos` / `facturacion.factura_rechazada.v1` | orquestador | pedido_id, motivo | Fallo de negocio: el cliente no puede ser facturado. |
| FacturaAnulada | evento | v1 | facturacion | `logiandes.eventos` / `facturacion.factura_anulada.v1` | orquestador | pedido_id | Compensación aplicada: se anuló una factura emitida tarde. |
| AsignarVehiculo | comando | v1 | orquestador | `logiandes.comandos` / `rastreo` | rastreo | pedido_id, zona | Paso 1 de la SAGA: reservar vehículo. |
| EmitirFactura | comando | v1 | orquestador | `logiandes.comandos` / `facturacion` | facturacion | pedido_id, cliente, total | Paso 2 de la SAGA: facturar. |
| ConfirmarPedido | comando | v1 | orquestador | `logiandes.comandos` / `pedidos` | pedidos | pedido_id | Paso 3 de la SAGA: confirmar el pedido. |
| LiberarVehiculo | comando | v1 | orquestador | `logiandes.comandos` / `rastreo` | rastreo | pedido_id | Compensación de AsignarVehiculo. |
| AnularFactura | comando | v1 | orquestador | `logiandes.comandos` / `facturacion` | facturacion | pedido_id | Compensación de EmitirFactura (factura que llegó después del tiempo límite). |
| CancelarPedido | comando | v1 | orquestador | `logiandes.comandos` / `pedidos` | pedidos | pedido_id, motivo | Compensación de la creación del pedido (cierra la SAGA como CANCELADO). |
