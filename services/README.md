# services/ · Servicios de LogiAndes con integración asíncrona (Tarea 5)

Productor de pedidos con **outbox transaccional**, **orquestador de la SAGA** con máquina de estados persistida y tres consumidores **idempotentes**: rastreo, facturación y notificaciones. Todos están escritos en Python 3.12 con pika, psycopg 3 y jsonschema, y se construyen como una sola imagen (`logiandes/servicios:1.0`).

```
services/
├── comun/plataforma.py     conexión AMQPS con reconexión, pool PostgreSQL (TLS verify-full), validación de esquemas,
│                           outbox + relevo con confirmaciones, consumidor idempotente con reintentos y DLQ
├── pedidos/app.py          API POST /pedidos (pedido + PedidoCreado en una transacción), comandos Confirmar/CancelarPedido
├── orquestador/app.py      SAGA (Parallel Saga, ADR-0006), compensaciones y barrido de tiempo límite
├── rastreo/app.py          AsignarVehiculo / LiberarVehiculo (compensación) / seguimiento al confirmarse
├── facturacion/app.py      EmitirFactura / AnularFactura (compensación) + fallos simulados
├── notificaciones/app.py   correo (simulado) ante PedidoCreado / Confirmado / Cancelado
├── carga/generador.py      carga sostenida contra la API (tasa y duración configurables)
├── sql/00-roles.sql        rol y esquema por servicio (contraseñas como variables de psql)
├── sql/10-tablas.sql       outbox, mensajes_procesados, mensajes_duplicados y tablas de negocio
├── scripts/                preparar-bd, reiniciar-datos, verificar.sql y las pruebas de los pasos 3 y 5
└── evidencias/             salidas de las pruebas
```

## Garantías y cómo se implementan

| Garantía | Implementación |
|---|---|
| Sin escritura dual | `encolar()` inserta el evento en `<esquema>.outbox` dentro de la transacción de negocio. El relevo publica con `confirm_delivery()` y `mandatory=True`, y solo después marca `enviado_en` |
| Publicación al menos una vez | Si se pierde la confirmación, la transacción del relevo no se confirma y la fila se reenvía. `outbox.publicaciones` cuenta los reenvíos |
| Consumo idempotente | `INSERT INTO mensajes_procesados … ON CONFLICT DO NOTHING` + el efecto de negocio en la **misma** transacción. El `ack` se envía después del commit. Cada duplicado queda registrado en `mensajes_duplicados` |
| Confirmación manual y prefetch acotado | `auto_ack=False`, `basic_qos(prefetch_count=20)` por consumidor |
| Errores transitorios | Copia con `x-intento+1` a `logiandes.reintentos` (5 s → 30 s → 2 min). Si se agotan los reintentos: `reject(requeue=False)` → DLQ |
| Contrato | Cada mensaje se valida contra `messaging/catalogo/esquemas/` al publicarlo y al recibirlo. Si es inválido va a la DLQ sin reintentos |
| Error no previsto | `nack(requeue=True)`. Al superar el `delivery-limit` 5 de la cola de quórum, va a la DLQ |
| Escalado | `CONSUMIDORES` y `RELEVOS` por réplica. El orquestador corre con 2 réplicas en competencia |

Para demostrar la idempotencia, los relevos publican a propósito **el 1 % de los mensajes dos veces** (`PROB_DUPLICAR=0.01`).

## Puesta en marcha

```bash
bash services/scripts/preparar-bd.sh             # roles, esquemas, tablas, flota (una vez)
cd services && docker compose up -d --build
curl -XPOST localhost:8080/pedidos -d '{"cliente":"CORP-01","zona":"QUITO","total":120.5}'
```

## Pruebas

```bash
bash scripts/prueba-dlq-reintentos.sh     # Paso 3 (≈ 8 min)
bash scripts/prueba-carga-fallas.sh       # Paso 5: 50 pedidos/s × 300 s con caída de un consumidor y de un nodo (≈ 15 min)
```

Clientes de prueba para provocar los caminos de la SAGA:

| Cliente o zona | Resultado |
|---|---|
| Zona `GALAPAGOS` | No hay flota: `VehiculoNoDisponible` |
| `MOROSO-*` | `FacturaRechazada` |
| `RUC-SRI-CAIDO` | Fallo transitorio permanente: reintentos, DLQ y tiempo límite |
| `ERROR-NO-PREVISTO` | `delivery-limit` y DLQ |
