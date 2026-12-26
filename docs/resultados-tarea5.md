# Resultados de la Tarea 5 · Integración asíncrona con bus de eventos y SAGA

Todo lo que sigue se midió en el laboratorio Docker (un equipo con 8 CPU): PostgreSQL de la T3 con 3 nodos y replicación síncrona por quórum, RabbitMQ con 3 nodos y los servicios de `services/`. Las cifras salen de los archivos de `services/evidencias/` y `messaging/evidencias/`.

## Requisitos frente a evidencias

| Requisito | Evidencia | Archivo |
|---|---|---|
| RabbitMQ 4.x, 3 nodos, colas de quórum | 4.1.8. `running_nodes` = rabbit1-3. 25/25 colas `quorum` con 3 réplicas | `messaging/evidencias/paso1-cluster-tls-*` |
| TLS | Solo 5671, 15671, 15691 y 25672. TLS 1.3 `TLS_AES_256_GCM_SHA384`, `Verify return code: 0`. Distribución Erlang `inet_tls`. Sin certificado de cliente → alerta 116. 5672, 15672 y 15692 cerrados | ídem |
| Usuario por servicio con permisos limitados | 6 usuarios, `configure=^$`, permisos de tópico por dominio. **19/19** casos de acceso permitido/denegado como se esperaba | `messaging/evidencias/paso1-permisos-*` |
| Definiciones como código | `generar_topologia.py` → `topologia.json` (5 exchanges, 25 colas, 37 bindings, 1 política). `permisos.json`. Catálogo de 15 mensajes con JSON Schema | `messaging/definiciones/`, `messaging/catalogo/` |
| Confirmaciones de publicación y outbox | `confirm_delivery()` + `mandatory=True`. Pedido y evento en la misma transacción. 1 048 reenvíos at-least-once en la corrida 2 sin efecto duplicado | `services/comun/plataforma.py` |
| 3 consumidores idempotentes, ack manual, prefetch acotado | Rastreo, facturación y notificaciones (más pedidos y orquestador). `mensajes_procesados` en la misma transacción. `prefetch=20`. 1 714 duplicados descartados en la corrida 2 | `verificacion*.txt` |
| DLX, DLQ por dominio, delivery-limit, reintentos 5 s/30 s/2 min | Reintentos observados a +5,0 s, +30,0 s y +120,1 s y luego DLQ. `delivery_limit` tras 6 entregas. Mensajes que violan el contrato → DLQ sin reintento | `services/evidencias/paso3-dlq-reintentos-*` |
| Alerta de DLQ | Prometheus `MensajesEnDLQ` en estado `firing` para facturacion, orquestador y notificaciones | `prometheus-alertas.json` |
| SAGA con compensación y ADR | Parallel Saga (aeo) orquestada. Compensaciones por vehículo no disponible, factura rechazada y tiempo límite | `docs/adr/0006-coordinacion-saga.md` |
| Carga 50/s × 5 min con un consumidor y un nodo caídos | 3 corridas de 15 000 pedidos cada una: **0 pérdidas y 0 duplicados en todas** | `services/evidencias/paso5-carga-fallas-*` |

## Tabla 1 · Verificación de no pérdida (corrida 2, configuración entregada)

| Métrica | Esperado | Medido | Evidencia |
|---|---|---|---|
| Pedidos registrados | N | **15 000** (15 000 respuestas `201`, 0 errores) | `SELECT count(*) FROM pedidos.pedidos` |
| Eventos publicados desde el outbox | N | **15 000** `PedidoCreado` (30 000 eventos de pedidos en total, 0 pendientes) | `… FROM pedidos.outbox WHERE enviado_en IS NOT NULL` |
| Eventos procesados por facturación | N − DLQ | **14 487** = 14 557 `EmitirFactura` publicados − **70** en la DLQ | `facturacion.mensajes_procesados` |
| Facturas duplicadas | 0 | **0** (y 0 notificaciones, asignaciones, seguimientos o transiciones repetidas) | `GROUP BY pedido_id HAVING count(*) > 1` |
| Mensajes en DLQ (justificados) | ≥ 0 | **73** en `facturacion.dlq` = 70 `message_id` distintos (todos `RUC-SRI-CAIDO`, causa `expired` tras 3 reintentos) + 3 copias de duplicados deliberados. Las demás DLQ: 0 | `scripts/dlq-resumen.sh` |
| SAGA en estado no final | 0 | **0**: 13 861 CONFIRMADO y 1 139 CANCELADO | `orquestador.sagas` |

Compensaciones ejecutadas en la corrida 2:
- 626 por `FacturaRechazada` (LiberarVehiculo y CancelarPedido);
- 443 por `VehiculoNoDisponible` (CancelarPedido);
- 70 por tiempo límite tras la DLQ (LiberarVehiculo y CancelarPedido).

Coherencia entre servicios, con valor 0 en todos los casos:
- pedido con estado distinto al de su saga;
- vehículo retenido en un pedido cancelado;
- factura vigente en un pedido cancelado;
- pedido confirmado sin factura o sin seguimiento;
- contador de flota distinto de las asignaciones.

## Las tres corridas: qué reveló la prueba y qué se corrigió

| | Corrida 1 | Corrida 2 (entregada) | Corrida 3 |
|---|---|---|---|
| Cambio | Configuración inicial: 2 consumidores en rastreo y notificaciones | Rastreo con `FOR UPDATE SKIP LOCKED` y 4 consumidores; notificaciones 4; facturación 3 | Además, 3 relevos de outbox en rastreo y facturación |
| Pérdidas / duplicados | 0 / 0 | 0 / 0 | 0 / 0 |
| API p50 / p95 | 43 / 165 ms | 51 / 265 ms | 338 / **578 ms** (incumple el SLO de 400 ms) |
| Tasa sostenida por el generador | 49,97/s | 49,98/s | **44,52/s** |
| Pico de mensajes en colas | 10 564 (rastreo 6 964) | 2 991 (facturación tras su caída) | 15 610 (orquestador 10 237) |
| Cuello de botella | Consumidores de rastreo: dos hilos esperan el bloqueo de la misma fila de vehículo. Ya acumulaba cola a t = 9 s, **sin fallas** | Relevo de la outbox de rastreo (1 hilo ≈ 50 publicaciones confirmadas/s): 8 368 filas pendientes al terminar la carga | Primario de PostgreSQL: más conexiones activas con commit síncrono de ≈ 10 ms degradan a todos, incluida la API |
| SAGA confirmada p50 / p95 | 174 / 184 s | 272 / 391 s | 457 / 560 s |
| Todo drenado en | 745 s | 946 s | ≈ 1 080 s |

Análisis:

1. **La corrección no depende del rendimiento.** En las tres corridas:
   - cada pedido produjo exactamente un `PedidoCreado`;
   - cada consumidor procesó todo lo publicado hacia él, menos la DLQ justificada;
   - ningún efecto se duplicó, aunque hubo entre 1 048 y 1 099 publicaciones repetidas por corrida (reenvíos por conexiones cortadas a mitad de lote y el 1 % de duplicados deliberados).

   La idempotencia por `message_id` y la outbox absorbieron las reconexiones: entre 39 y 52 conexiones abiertas por corrida (incluidas las iniciales) tras matar `rabbit2` y `svc-facturacion`.
2. **El consumidor detenido 75 s** dejó ≈ 3 000 mensajes en `facturacion.entrada`. Al volver, los procesó sin pérdidas. Lo que tardó en vaciarse la cola depende del margen de capacidad que sobra a 50 pedidos/s.
3. **El nodo detenido** (`docker stop -t 0 rabbit2`, equivalente a un SIGKILL) cortó las conexiones de los clientes conectados a él (`SSLEOFError`). Se reconectaron a rabbit1 o rabbit3 en 1-2 s. Las colas de quórum siguieron con 2 de 3 réplicas. Al volver, el nodo recuperó sus réplicas: en la verificación final las 25 colas tienen 3 miembros en las tres corridas.

   **Hallazgo:** los líderes **no** se redistribuyen solos. 4 de las 5 colas `.entrada` quedaron con su líder en rabbit1, que llegó a 145 % de CPU. `rabbitmq-queues rebalance quorum` iguala el número de líderes (12/4/9 → 9/7/9), pero no el tráfico: 3 colas calientes siguieron en rabbit1. Se incorpora al runbook (R-30).
4. **El techo lo pone la base de datos compartida.** Cada pedido genera ≈ 10 transacciones de consumo (149 000 mensajes procesados para 15 000 pedidos), más la de la API y las de los relevos, y cada commit espera la réplica síncrona (ADR-0004), unos 10 ms medidos. A 50 pedidos/s el sistema funciona sin cola mientras no hay fallas: la prueba corta de 40 s con la configuración de la corrida 2 terminó con las colas en 0. Pero el margen es pequeño, así que recuperar un retraso cuesta minutos. Añadir concurrencia solo mueve el cuello de botella (corrida 2) o satura el primario (corrida 3).

   La mejora estructural es publicar con confirmaciones asíncronas en lote: un relevo con `SelectConnection` o aio-pika en lugar de un `basic_publish` bloqueante por mensaje. Con eso, cada transacción del relevo marca muchos mensajes.

   Contexto de negocio: la demanda real (2 500 pedidos/día, picos de decenas por minuto) es unas 1 700 veces menor que la prueba.

## Actualización de la revisión Well-Architected (Tarea 1)

| ID | Riesgo previo | Estado tras la T5 | Comentario |
|---|---|---|---|
| C2 «no perder pedidos» | Objetivo | **Demostrado en la integración** | 3 × 15 000 pedidos con fallas: 0 perdidos y 0 duplicados |
| R-01 | HRI · BD de rastreo en un solo nodo | **Parcialmente mitigado** | Asignaciones y seguimientos de rastreo viven en su esquema dentro del clúster Patroni replicado. Pendiente: histórico GPS (TimescaleDB) |
| R-14 | MRI · Histórico GPS sin particionar | Abierto → T6/PF | Fuera del flujo de pedidos |
| R-20 | HRI · HAProxy único | Abierto → T6 | Ahora 5 servicios dependen de él. En Kubernetes pasa a 2 réplicas detrás de un Service |
| R-22 | MRI · API REST de Patroni sin TLS | Abierto → T6 | — |
| R-24 | MRI · RTO de PITR sin fases | Abierto → PF | — |
| R-26 | HRI · Vault en un nodo | Abierto → PF | Sin cambios en esta tarea |

Riesgos nuevos:

| ID | Pilar | Hallazgo | Severidad | Acción | Tarea |
|---|---|---|---|---|---|
| R-29 | Rendimiento / Fiabilidad | El primario de PostgreSQL con commit síncrono limita el ritmo de la integración: tras 75 s de caída de un consumidor a 50 pedidos/s, el retraso tarda de 7 a 15 min en vaciarse | MRI | Relevo con confirmaciones asíncronas en lote. Alerta por antigüedad del mensaje más viejo de la outbox y de cada cola. Escalado por longitud de cola con KEDA | T7 |
| R-30 | Fiabilidad | Los líderes de quórum se concentran en los nodos que quedaron vivos tras una caída | MRI | Runbook: `rabbitmq-queues rebalance quorum` tras reincorporar un nodo. Vigilar la CPU por nodo. En Kubernetes, `podAntiAffinity` y un nodo por zona | T6 |
| R-31 | Excelencia operativa | Sin trazas distribuidas: la correlación depende de `saga_id` y `pedido_id` en la base de datos | MRI | OpenTelemetry en los 5 servicios, con propagación de contexto en las cabeceras AMQP | T6 |
| R-32 | Fiabilidad | Tiempo límite fijo de 300 s: si la cola de asignación superara 300 s, se compensarían pedidos que sí iban a confirmarse | LRI | Medir el tiempo de permanencia por paso y ajustar el límite. Las respuestas tardías ya se compensan (`LiberarVehiculo` y `AnularFactura` tardíos) | T7 |
| R-33 | Costo | Amazon MQ para RabbitMQ en clúster de 3 × mq.m5.large costaría del orden de USD 600/mes (precio de lista aproximado), casi todo el presupuesto de USD 700 | MRI | Operar RabbitMQ con el Cluster Operator en los nodos del clúster de Kubernetes de la T6 | T6 |

Pilares:
- **Seguridad:** TLS en todos los tramos; un usuario por servicio, sin `configure` y con permisos de tópico; un esquema y un rol de base de datos por servicio con límite de conexiones; sin secretos en Git.
- **Excelencia operativa:** topología, permisos y catálogo como código; scripts de prueba reproducibles; runbook de DLQ.
