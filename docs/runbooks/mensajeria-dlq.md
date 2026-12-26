# Runbook · Mensajes en DLQ y caída de un nodo RabbitMQ

**Disparadores:**
- Alerta `MensajesEnDLQ`: `logiandes:dlq_mensajes > 0` durante 30 s.
- Alerta `NodoRabbitCaido`.

**Responsable:** guardia de plataforma. **Objetivo:** diagnosticar en menos de 15 min y tener un plan en menos de 1 h.

## 1. Diagnóstico de la DLQ

1. Identifique la cola: la etiqueta `queue` de la alerta (`<dominio>.dlq`).
2. Inspeccione los mensajes **sin consumirlos** con la API de gestión y `ackmode=ack_requeue_true`:
   ```bash
   curl -s --cacert ca.crt -u admin-logiandes:… https://rabbit1:15671/api/queues/logiandes/<d>.dlq/get \
     -X POST -H 'content-type: application/json' -d '{"count":10,"ackmode":"ack_requeue_true","encoding":"auto"}'
   ```
3. Clasifique cada mensaje por sus cabeceras:

| Señal | Causa | Acción |
|---|---|---|
| `x-first-death-reason = rejected` y `x-intento = 3` | Se agotaron los reintentos de un error transitorio (p. ej. el SRI no responde) | Confirme que la dependencia se recuperó y **reinyecte** (paso 2) |
| `rejected` sin `x-intento` | Mensaje que viola el contrato (JSON o esquema inválidos) | **No reinyectar**. Abra un incidente al productor (`app_id`) y descarte el mensaje tras guardarlo |
| `delivery_limit` | Error no previsto del consumidor (defecto) | Corrija y despliegue el consumidor, y después reinyecte |

4. Revise la SAGA del pedido: `SELECT * FROM orquestador.sagas WHERE pedido_id = '…'`. Si superó los 300 s, el orquestador **ya compensó** (CANCELADO). En ese caso **no reinyecte** el comando: el consumidor lo aplicaría y el orquestador tendría que emitir otra compensación tardía (`AnularFactura`).

## 2. Reinyección

Use una shovel temporal de `<d>.dlq` hacia `logiandes.retorno` con clave `<d>.entrada`, con `src-delete-after: queue-length` para que se detenga sola. El consumidor es idempotente: si el efecto ya se aplicó, el mensaje se descarta como duplicado.

```bash
rabbitmqctl set_parameter -p logiandes shovel reinyectar-<d> \
  '{"src-protocol":"amqp091","src-uri":"amqp://","src-queue":"<d>.dlq","src-delete-after":"queue-length",
    "dest-protocol":"amqp091","dest-uri":"amqp://","dest-exchange":"logiandes.retorno","dest-exchange-key":"<d>.entrada"}'
```

Requiere el plugin `rabbitmq_shovel`, que se habilita solo durante la operación.

## 3. Caída de un nodo

- Con 3 réplicas por cola, el clúster tolera la caída de 1 nodo: el quórum es 2 de 3.
- Las colas cuyo líder estaba en el nodo caído eligen otro líder en segundos.
- Los clientes se reconectan a otro nodo (`RABBIT_HOSTS`).
- Al volver el nodo, la reconciliación continua le devuelve sus réplicas. Compruébelo con `rabbitmqctl list_queues -p logiandes name members leader`.
- Si caen 2 nodos, las colas dejan de aceptar escrituras (`pause_minority`). La API de pedidos **sigue aceptando pedidos**: quedan en la outbox y se publican al recuperarse el quórum.

## 4. Después de reincorporar un nodo: rebalancear líderes (hallazgo R-30)

Tras la caída y vuelta de `rabbit2` en el Paso 5, 4 de las 5 colas `.entrada` quedaron con su líder en `rabbit1` (145 % de CPU). Una vez que el nodo esté sano:

```bash
docker exec rabbit1 rabbitmq-queues rebalance quorum --vhost-pattern logiandes
docker exec rabbit1 rabbitmqctl list_queues -p logiandes name leader      # comprobar el reparto
```

El rebalanceo iguala el **número** de líderes por nodo (de 12/4/9 a 9/7/9 en la prueba), no el tráfico. Si las colas calientes siguen en un mismo nodo, repítalo fuera de la hora pico y vigile la CPU por nodo en Prometheus.
