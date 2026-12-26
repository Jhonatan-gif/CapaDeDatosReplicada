"""Paso 1 · Prueba de mínimo privilegio de los usuarios por servicio.

Cada caso abre una conexión AMQPS con un usuario de servicio e intenta una
operación; se espera PERMITIDO o DENEGADO. No deja mensajes en las colas de
negocio (las publicaciones permitidas usan claves sin binding y los consumos
se cancelan de inmediato devolviendo cualquier mensaje recibido).

    python prueba_permisos.py /secretos /ca.crt
"""
import json
import ssl
import sys

import pika
import pika.exceptions as px

SECRETOS, CA = sys.argv[1], sys.argv[2]


def conectar(usuario, clave=None):
    ctx = ssl.create_default_context(cafile=CA)
    clave = clave or open(f"{SECRETOS}/{usuario}").read().strip()
    return pika.BlockingConnection(pika.ConnectionParameters(
        "rabbit1", 5671, "logiandes", pika.PlainCredentials(usuario, clave),
        ssl_options=pika.SSLOptions(ctx, "rabbit1"), connection_attempts=1, socket_timeout=5))


def publicar(usuario, exchange, rk):
    c = conectar(usuario)
    try:
        ch = c.channel()
        ch.confirm_delivery()
        ch.basic_publish(exchange, rk, b'{"prueba": true}')
        return "PERMITIDO", ""
    except px.UnroutableError:
        return "PERMITIDO", "(aceptado; sin binding para esa clave)"
    finally:
        if c.is_open:
            c.close()


def consumir(usuario, cola):
    c = conectar(usuario)
    try:
        ch = c.channel()
        ch.basic_qos(prefetch_count=1)
        recibidos = []
        tag = ch.basic_consume(cola, lambda ch_, m, p, b: recibidos.append(m.delivery_tag))
        c.process_data_events(0.2)
        for t in recibidos:
            ch.basic_nack(t, requeue=True)
        ch.basic_cancel(tag)
        return "PERMITIDO", ""
    finally:
        if c.is_open:
            c.close()


def declarar(usuario, cola):
    c = conectar(usuario)
    try:
        c.channel().queue_declare(cola, durable=True, arguments={"x-queue-type": "quorum"})
        return "PERMITIDO", ""
    finally:
        if c.is_open:
            c.close()


def borrar(usuario, cola):
    c = conectar(usuario)
    try:
        c.channel().queue_delete(cola)
        return "PERMITIDO", ""
    finally:
        if c.is_open:
            c.close()


def purgar(usuario, cola):
    c = conectar(usuario)
    try:
        c.channel().queue_purge(cola)
        return "PERMITIDO", ""
    finally:
        if c.is_open:
            c.close()


CASOS = [
    # (usuario, descripción, función, args, esperado)
    ("svc-pedidos", "publicar evento propio en logiandes.eventos (pedidos.*)", publicar, ("logiandes.eventos", "pedidos.prueba.v0"), "PERMITIDO"),
    ("svc-pedidos", "consumir su cola pedidos.entrada", consumir, ("pedidos.entrada",), "PERMITIDO"),
    ("svc-pedidos", "publicar un comando en logiandes.comandos", publicar, ("logiandes.comandos", "facturacion"), "DENEGADO"),
    ("svc-pedidos", "declarar una cola nueva", declarar, ("cola-no-autorizada",), "DENEGADO"),
    ("svc-pedidos", "consumir facturacion.entrada", consumir, ("facturacion.entrada",), "DENEGADO"),
    ("svc-orquestador", "publicar comando en logiandes.comandos", publicar, ("logiandes.comandos", "sin-destino"), "PERMITIDO"),
    ("svc-orquestador", "publicar en logiandes.eventos", publicar, ("logiandes.eventos", "pedidos.pedido_creado.v1"), "DENEGADO"),
    ("svc-orquestador", "borrar su propia DLQ", borrar, ("orquestador.dlq",), "DENEGADO"),
    ("svc-rastreo", "publicar evento propio (rastreo.*)", publicar, ("logiandes.eventos", "rastreo.prueba.v0"), "PERMITIDO"),
    ("svc-rastreo", "suplantar un evento de pedidos (pedidos.pedido_creado.v1)", publicar, ("logiandes.eventos", "pedidos.pedido_creado.v1"), "DENEGADO"),
    ("svc-facturacion", "consumir facturacion.entrada", consumir, ("facturacion.entrada",), "PERMITIDO"),
    ("svc-facturacion", "consumir rastreo.entrada", consumir, ("rastreo.entrada",), "DENEGADO"),
    ("svc-facturacion", "purgar facturacion.dlq", purgar, ("facturacion.dlq",), "DENEGADO"),
    ("svc-notificaciones", "consumir notificaciones.entrada", consumir, ("notificaciones.entrada",), "PERMITIDO"),
    ("svc-notificaciones", "publicar en logiandes.eventos", publicar, ("logiandes.eventos", "pedidos.pedido_cancelado.v1"), "DENEGADO"),
    ("svc-notificaciones", "leer la DLQ de facturación", consumir, ("facturacion.dlq",), "DENEGADO"),
    ("svc-monitoreo", "consumir orquestador.entrada", consumir, ("orquestador.entrada",), "DENEGADO"),
]


def main():
    filas, ok = [], 0
    for usuario, desc, f, args, esperado in CASOS:
        try:
            obtenido, detalle = f(usuario, *args)
        except (px.ChannelClosedByBroker, px.ChannelClosed) as e:
            obtenido, detalle = "DENEGADO", f"{getattr(e, 'reply_code', '')} {getattr(e, 'reply_text', e)}"
        except px.ProbableAccessDeniedError as e:
            obtenido, detalle = "DENEGADO", str(e)
        cumple = obtenido == esperado
        ok += cumple
        filas.append({"usuario": usuario, "operacion": desc, "esperado": esperado,
                      "obtenido": obtenido, "cumple": cumple, "detalle": detalle[:160]})
        print(f"{'OK ' if cumple else 'XX '} {usuario:<19} {desc:<58} {obtenido:<10} {detalle[:90]}")
    # Contraseña incorrecta
    try:
        conectar("svc-pedidos", "clave-incorrecta")
        r = "PERMITIDO"
    except (px.ProbableAuthenticationError, px.AuthenticationError, px.AMQPConnectionError) as e:
        r = "DENEGADO"
        d = type(e).__name__
    cumple = r == "DENEGADO"
    ok += cumple
    filas.append({"usuario": "svc-pedidos", "operacion": "conectar con contraseña incorrecta",
                  "esperado": "DENEGADO", "obtenido": r, "cumple": cumple, "detalle": d})
    print(f"{'OK ' if cumple else 'XX '} {'svc-pedidos':<19} {'conectar con contraseña incorrecta':<58} {r:<10} {d}")
    # Usuario guest inexistente
    try:
        conectar("guest", "guest")
        r = "PERMITIDO"
    except (px.ProbableAuthenticationError, px.AuthenticationError, px.AMQPConnectionError) as e:
        r, d = "DENEGADO", type(e).__name__
    cumple = r == "DENEGADO"
    ok += cumple
    filas.append({"usuario": "guest", "operacion": "conectar con guest/guest", "esperado": "DENEGADO",
                  "obtenido": r, "cumple": cumple, "detalle": d})
    print(f"{'OK ' if cumple else 'XX '} {'guest':<19} {'conectar con guest/guest':<58} {r:<10} {d}")
    print(f"\nResultado: {ok}/{len(filas)} casos cumplen lo esperado")
    json.dump(filas, open("/salida/permisos.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
