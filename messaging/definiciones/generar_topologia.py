"""Genera definiciones/topologia.json: exchanges, colas, bindings y políticas
de la mensajería de LogiAndes (Tarea 5). La topología es código: se modifica
aquí, se regenera el JSON y se importa con scripts/configurar.sh.

    python generar_topologia.py > topologia.json

Convenciones por dominio <d> (pedidos, orquestador, rastreo, facturacion, notificaciones):
  <d>.entrada              cola de quórum principal del servicio
  <d>.reintento.{5s,30s,2m} colas de espera con TTL; al vencer vuelven a <d>.entrada
  <d>.dlq                  cola de mensajes fallidos (dead letter queue) del dominio
"""
import json

VHOST = "logiandes"
DOMINIOS = ["pedidos", "orquestador", "rastreo", "facturacion", "notificaciones"]
REINTENTOS = [("5s", 5_000), ("30s", 30_000), ("2m", 120_000)]
LIMITE_ENTREGAS = 5

# Suscripciones a eventos de dominio (exchange topic logiandes.eventos).
# Clave de enrutamiento: <dominio-emisor>.<evento>.v<versión>
SUSCRIPCIONES = {
    "orquestador": [
        "pedidos.pedido_creado.v1",
        "pedidos.pedido_confirmado.v1",
        "pedidos.pedido_cancelado.v1",
        "rastreo.*.v1",
        "facturacion.*.v1",
    ],
    "rastreo": ["pedidos.pedido_confirmado.v1"],
    "notificaciones": [
        "pedidos.pedido_creado.v1",
        "pedidos.pedido_confirmado.v1",
        "pedidos.pedido_cancelado.v1",
    ],
}
# Comandos (exchange direct logiandes.comandos): clave = servicio destinatario
DESTINATARIOS_DE_COMANDOS = ["pedidos", "rastreo", "facturacion"]


def exchange(nombre, tipo):
    return {"name": nombre, "vhost": VHOST, "type": tipo, "durable": True,
            "auto_delete": False, "internal": False, "arguments": {}}


def cola(nombre, argumentos):
    return {"name": nombre, "vhost": VHOST, "durable": True, "auto_delete": False,
            "arguments": {"x-queue-type": "quorum", "x-quorum-initial-group-size": 3,
                          **argumentos}}


def enlace(origen, destino, clave):
    return {"source": origen, "vhost": VHOST, "destination": destino,
            "destination_type": "queue", "routing_key": clave, "arguments": {}}


exchanges = [
    exchange("logiandes.eventos", "topic"),      # hechos de dominio (pub/sub)
    exchange("logiandes.comandos", "direct"),    # órdenes del orquestador a un servicio
    exchange("logiandes.reintentos", "direct"),  # entrada a las colas de espera
    exchange("logiandes.retorno", "direct"),     # salida de las colas de espera
    exchange("logiandes.dlx", "direct"),         # dead letter exchange
]
colas, enlaces = [], []

for d in DOMINIOS:
    principal = f"{d}.entrada"
    colas.append(cola(principal, {
        "x-dead-letter-exchange": "logiandes.dlx",
        "x-dead-letter-routing-key": principal,
    }))
    colas.append(cola(f"{d}.dlq", {}))
    enlaces.append(enlace("logiandes.dlx", f"{d}.dlq", principal))
    enlaces.append(enlace("logiandes.retorno", principal, principal))
    for etiqueta, ttl in REINTENTOS:
        espera = f"{d}.reintento.{etiqueta}"
        colas.append(cola(espera, {
            "x-message-ttl": ttl,
            "x-dead-letter-exchange": "logiandes.retorno",
            "x-dead-letter-routing-key": principal,
        }))
        enlaces.append(enlace("logiandes.reintentos", espera, f"{d}.{etiqueta}"))
    for clave in SUSCRIPCIONES.get(d, []):
        enlaces.append(enlace("logiandes.eventos", principal, clave))
    if d in DESTINATARIOS_DE_COMANDOS:
        enlaces.append(enlace("logiandes.comandos", principal, d))
# Las respuestas a los comandos son eventos (VehiculoAsignado, FacturaEmitida…)
# y llegan al orquestador por sus suscripciones.

politicas = [
    {
        # Todas las colas de quórum del vhost: límite de entregas y
        # dead-lettering «al menos una vez» (no se pierde el mensaje al pasar a la DLQ).
        "vhost": VHOST, "name": "logiandes-quorum",
        "pattern": r"^(pedidos|orquestador|rastreo|facturacion|notificaciones)\.",
        "apply-to": "quorum_queues", "priority": 10,
        "definition": {
            "delivery-limit": LIMITE_ENTREGAS,
            "dead-letter-strategy": "at-least-once",
            "overflow": "reject-publish",
        },
    },
]

print(json.dumps({
    "rabbit_version": "4.1.8",
    "vhosts": [{"name": VHOST}],
    "exchanges": exchanges,
    "queues": colas,
    "bindings": enlaces,
    "policies": politicas,
}, indent=2, ensure_ascii=False))
