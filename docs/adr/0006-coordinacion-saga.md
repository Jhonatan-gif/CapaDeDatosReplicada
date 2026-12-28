# ADR 0006 · Coordinación de la SAGA del flujo de pedido

- **Estado:** Aceptado · Tarea 5 (26-12-2026)
- **Decisores:** equipo de arquitectura de LogiAndes (autor: J. Tipán)
- **Relacionado con:** ADR-0001 (estilo: servicios con integración por eventos y outbox), ADR-0004 (replicación síncrona por quórum), Tarea 5 (`services/`, `messaging/`), ADR-0005b (plataforma de almacenamiento; el número 0006 se usó en `entregable-4`)

## Contexto

Un pedido de LogiAndes atraviesa tres servicios con bases de datos propias (esquemas `pedidos`, `rastreo` y `facturacion`, con usuarios de base de datos distintos). No hay transacción distribuida: si se reserva un vehículo y luego falla la facturación, alguien tiene que deshacer la reserva y cancelar el pedido. El flujo de referencia (Figura 2 del enunciado) es:

1. registrar el pedido;
2. asignar un vehículo (puede fallar: «no hay vehículo disponible»);
3. emitir la factura (puede fallar: cliente moroso, o el SRI no responde);
4. confirmar el pedido.

Cada paso tiene una compensación: liberar el vehículo, anular la factura y cancelar el pedido.

Fuerzas que vienen de la Tarea 1 y de las tareas anteriores:

- **C2 «no perder pedidos»** y consistencia verificable. El docente evalúa que cada SAGA termine en CONFIRMADO o CANCELADO y que las compensaciones se ejecuten. Hace falta poder responder, para cualquier pedido, «¿en qué paso está y por qué?».
- **Disponibilidad de la API y SLO p95 < 400 ms en escritura.** El cliente no debe esperar a rastreo ni a facturación (el SRI puede tardar minutos).
- **Equipo de 4 personas y presupuesto ≤ USD 700/mes.** Se prefiere la opción que se entiende y se opera con menos esfuerzo y que no exige infraestructura nueva.
- **Escala esperada:** 2 500 pedidos/día (≈ 0,03/s de media, picos de decenas por segundo). La prueba de la tarea exige 50/s sostenidos. En las Tareas 6 y 7 los servicios pasan a Kubernetes y escalan con KEDA según la longitud de las colas.

## Opciones (taxonomía de Ford et al., 2022, cap. 12)

Ford et al. clasifican las sagas en tres dimensiones:
- **comunicación:** síncrona o asíncrona;
- **consistencia:** atómica o eventual;
- **coordinación:** orquestada o coreografiada.

Las combinaciones dan ocho patrones. Se descartan de entrada:
- las variantes **atómicas** (Epic, Phone Tag, Fantasy Fiction, Horror Story), porque exigen transacción distribuida entre bases de datos separadas;
- las variantes **síncronas con consistencia eventual** (Fairy Tale, Time Travel), porque acoplan la disponibilidad de la API a la del SRI.

Quedan tres candidatas:

| | A · **Parallel Saga (aeo)** · asíncrona, eventual, **orquestada** | B · **Anthology Saga (aec)** · asíncrona, eventual, **coreografiada** | C · **Fairy Tale (seo)** · síncrona, eventual, orquestada |
|---|---|---|---|
| Cómo funciona | Un orquestador con máquina de estados persistida recibe los eventos y emite el comando siguiente o la compensación | Cada servicio reacciona a los eventos de otros y publica los suyos; no hay coordinador | El servicio de pedidos llama por HTTP a rastreo y facturación y espera la respuesta |
| Acoplamiento | Bajo en el tiempo (colas). Los servicios no se conocen entre sí; solo el orquestador conoce el flujo | El más bajo entre servicios, pero el flujo queda repartido: cada servicio conoce los eventos de los demás | Alto: temporal (todos deben estar arriba) y de interfaz |
| Manejo de errores | Centralizado: el orquestador decide la compensación, aplica el tiempo límite y deja una bitácora de transiciones | Distribuido: cada servicio debe saber qué compensar y cuándo. Los tiempos límite y las compensaciones cruzadas son difíciles de seguir | Simple en el código (try/except), pero un fallo transitorio del SRI hace fallar la petición del cliente |
| Escalabilidad / elasticidad | Alta: competing consumers en cada cola. El orquestador es un servicio más que escala por réplicas (2 en la prueba) | La más alta: no hay coordinador que escalar | Limitada por la cadena síncrona y los hilos bloqueados |
| Observabilidad del estado | Una tabla (`orquestador.sagas`) responde «dónde está cada pedido» | Hay que reconstruirla correlacionando eventos de varios servicios | Solo mientras dura la petición |
| Complejidad para un equipo de 4 | Media: un servicio adicional, pero con lógica explícita y probable | Alta: comportamiento emergente, difícil de probar y de explicar | Baja |

## Decisión

Se adopta la **opción A: Parallel Saga (aeo), orquestada, asíncrona y con consistencia eventual.**

- **Orquestador** (`services/orquestador/app.py`). La máquina de estados se guarda en `orquestador.sagas` y cada transición en `orquestador.saga_transiciones`. Estados:
  - camino feliz: `ASIGNANDO_VEHICULO → FACTURANDO → CONFIRMANDO → CONFIRMADO`;
  - compensación: `COMPENSANDO_VEHICULO → CANCELANDO → CANCELADO`.
- **Atomicidad local.** En cada mensaje se guardan en una sola transacción de PostgreSQL:
  - el registro del `message_id` en `mensajes_procesados` (idempotencia);
  - la transición de estado;
  - el comando siguiente, escrito en la outbox del orquestador.

  Si el proceso muere a mitad, no queda nada a medias. El mensaje se vuelve a entregar y se reprocesa o se descarta como duplicado.
- **Compensaciones:**

| Disparador | Tipo | Compensación |
|---|---|---|
| `VehiculoNoDisponible` | Fallo de negocio | `CancelarPedido` |
| `FacturaRechazada` (cliente moroso) | Fallo de negocio | `LiberarVehiculo`, y después `CancelarPedido` |
| Tiempo límite (300 s sin respuesta en `ASIGNANDO_VEHICULO` o `FACTURANDO`), p. ej. `EmitirFactura` terminó en la DLQ tras 5 s/30 s/2 min | Fallo técnico | Las mismas, según el paso |
| `FacturaEmitida` o `VehiculoAsignado` que llegan **después** de que la saga expiró | Respuesta tardía | `AnularFactura` o `LiberarVehiculo` |

- **Comandos idempotentes también por negocio.** `LiberarVehiculo` informa «liberado» aunque no hubiera reserva. `AsignarVehiculo` repetido devuelve la reserva existente.
- **Los consumidores que no forman parte de la transacción de negocio no pasan por el orquestador:**
  - **notificaciones** reacciona a `PedidoCreado`, `PedidoConfirmado` y `PedidoCancelado`;
  - **rastreo** abre el seguimiento con `PedidoConfirmado`.

  Se toma lo mejor de la coreografía donde no hay nada que compensar.

## Consecuencias

**Positivas**
- La prueba del Paso 5 se verifica con consultas simples: estados no finales = 0, compensaciones por causa, coherencia entre pedido y saga.
- El cliente recibe `201` en milisegundos. La API no depende de RabbitMQ (outbox) ni de rastreo o facturación.
- Agregar un paso (p. ej. reservar andén en la Tarea 6) cambia un solo servicio.

**Negativas y mitigaciones**
- **El orquestador concentra la carga:** ≈ 5 mensajes por pedido, frente a ≈ 1 en los demás. Con una sola réplica la cola llegó a 886 mensajes a 50 pedidos/s, porque cada transacción tarda ≈ 10 ms por la replicación síncrona del ADR-0004. Se escala con réplicas en competencia (2 réplicas × 4 consumidores, sin cola acumulada). En la T7, KEDA lo hará según `orquestador.entrada`.
- **El orquestador es un punto de acoplamiento lógico:** conoce todo el flujo. Se acota con un catálogo de mensajes versionado (`messaging/catalogo/`) y esquemas validados en ambos extremos.
- **El orden global de los mensajes no está garantizado** (relevos en paralelo y reentregas). La máquina de estados ignora y registra los eventos que llegan fuera de estado, y compensa los que llegan tarde.
- **El tiempo límite de 300 s es una decisión de negocio:** debe superar la suma de reintentos (155 s) más la peor indisponibilidad tolerada de un consumidor. Si el SRI tiene caídas más largas, se sube o se reemplaza por una cola de «pendiente de autorización».

## Cumplimiento

- `services/scripts/prueba-carga-fallas.sh` y `scripts/verificar.sql` (Paso 5): 0 sagas en estado no final, 0 facturas duplicadas, 0 pedidos con estado distinto al de su saga.
- `services/scripts/prueba-dlq-reintentos.sh` (Paso 3): compensación por tiempo límite tras la DLQ.

## Referencias

- Ford, N., Richards, M., Sadalage, P. y Dehghani, Z. (2022). *Software Architecture: The Hard Parts*. O'Reilly. Caps. 11 y 12.
- Indrasiri, K. y Suhothayan, S. (2021). *Design Patterns for Cloud Native Applications*. O'Reilly. Caps. 2 y 5.
