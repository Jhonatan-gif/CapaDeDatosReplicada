"""Servicio de notificaciones (consumidor de eventos de pedido).

No participa en la SAGA: reacciona a PedidoCreado, PedidoConfirmado y
PedidoCancelado y «envía» (simulado) un correo al cliente. El envío y el
message_id se registran en la misma transacción: un duplicado no genera un
segundo correo.
"""
from comun.plataforma import consumir, iniciar_metricas, servir_consultas

PLANTILLAS = {"PedidoCreado": "pedido-recibido", "PedidoConfirmado": "pedido-confirmado",
              "PedidoCancelado": "pedido-cancelado"}


def notificar(db, sobre):
    db.execute("INSERT INTO notificaciones (pedido_id, plantilla, canal) VALUES (%s, %s, 'correo')",
               (sobre["datos"]["pedido_id"], PLANTILLAS[sobre["tipo"]]))


if __name__ == "__main__":
    iniciar_metricas()
    servir_consultas({})          # solo /salud y /listo para las sondas (Tarea 7)
    consumir({t: notificar for t in PLANTILLAS})
