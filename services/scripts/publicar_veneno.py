"""Simula un productor defectuoso: publica con la cuenta de pedidos dos mensajes
que violan el contrato (uno que no es JSON y otro con un esquema inválido).
Los consumidores deben rechazarlos sin reintentar -> DLQ."""
import json
import ssl
import uuid

import pika

ctx = ssl.create_default_context(cafile="/certs/rabbit-ca.crt")
c = pika.BlockingConnection(pika.ConnectionParameters(
    "rabbit2", 5671, "logiandes",
    pika.PlainCredentials("svc-pedidos", open("/run/secrets/rabbit").read().strip()),
    ssl_options=pika.SSLOptions(ctx, "rabbit2")))
ch = c.channel()
ch.confirm_delivery()
mid1, mid2 = str(uuid.uuid4()), str(uuid.uuid4())
ch.basic_publish("logiandes.eventos", "pedidos.pedido_creado.v1", b"esto no es JSON {",
                 pika.BasicProperties(message_id=mid1, type="PedidoCreado", delivery_mode=2))
malo = {"tipo": "PedidoCreado", "version": 1, "id": mid2, "saga_id": None, "pedido_id": str(uuid.uuid4()),
        "ocurrido_en": "2026-12-26T00:00:00+00:00", "emisor": "pedidos",
        "datos": {"pedido_id": str(uuid.uuid4()), "cliente": "CORP-01", "zona": "MARTE", "total": -5}}
ch.basic_publish("logiandes.eventos", "pedidos.pedido_creado.v1", json.dumps(malo).encode(),
                 pika.BasicProperties(message_id=mid2, type="PedidoCreado", delivery_mode=2))
print(json.dumps({"no_json": mid1, "esquema_invalido": mid2}))
c.close()
