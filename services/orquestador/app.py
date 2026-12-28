"""Orquestador de la SAGA del pedido (máquina de estados persistida).

Tipo de saga (Ford et al., 2022): «Parallel Saga» (aeo) — comunicación
asíncrona, consistencia eventual, coordinación orquestada.

  ASIGNANDO_VEHICULO --VehiculoAsignado--> FACTURANDO --FacturaEmitida--> CONFIRMANDO --PedidoConfirmado--> CONFIRMADO
        |                                      |
        | VehiculoNoDisponible                 | FacturaRechazada / tiempo agotado
        v                                      v
     CANCELANDO <--VehiculoLiberado-- COMPENSANDO_VEHICULO (LiberarVehiculo)
        | PedidoCancelado
        v
     CANCELADO

Cada transición, el comando siguiente (en la outbox) y el message_id procesado
se guardan en una sola transacción: si el proceso muere, nada queda a medias.
"""
import os
import time
import uuid

from psycopg.types.json import Jsonb

from comun.plataforma import consumir, encolar, hilo, iniciar_metricas, iniciar_relevos, log, pool, servir_consultas

NS_SAGA = uuid.UUID("6f1c3a52-6b0e-4c8e-9a51-1a3d0c2b7e10")
TIEMPO_LIMITE_S = int(os.environ.get("SAGA_TIEMPO_LIMITE_S", "300"))
FINALES = ("CONFIRMADO", "CANCELADO")


def comando(db, saga, destino, tipo, datos):
    encolar(db, "logiandes.comandos", destino, tipo, saga["pedido_id"], datos, saga["saga_id"])


def cargar(db, pedido_id):
    f = db.execute(
        "SELECT saga_id, pedido_id, estado, datos, vehiculo_id FROM sagas WHERE pedido_id = %s FOR UPDATE",
        (pedido_id,)).fetchone()
    if not f:
        return None
    return {"saga_id": f[0], "pedido_id": f[1], "estado": f[2], "datos": f[3], "vehiculo_id": f[4]}


def transicion(db, saga, hacia, causa, compensacion=None, **campos):
    sets = ["estado = %s", "actualizada_en = clock_timestamp()"]
    vals = [hacia]
    for k, v in campos.items():
        sets.append(f"{k} = %s")
        vals.append(v)
    if compensacion:
        sets.append("compensaciones = array_append(compensaciones, %s)")
        vals.append(compensacion)
    if hacia in FINALES:
        sets.append("terminada_en = clock_timestamp()")
    db.execute(f"UPDATE sagas SET {', '.join(sets)} WHERE saga_id = %s", (*vals, saga["saga_id"]))
    db.execute("INSERT INTO saga_transiciones (saga_id, desde, hacia, causa) VALUES (%s, %s, %s, %s)",
               (saga["saga_id"], saga["estado"], hacia, causa))
    saga["estado"] = hacia


def ignorar(saga, sobre):
    log.info("%s ignorado: saga %s en estado %s", sobre["tipo"],
             saga["saga_id"] if saga else "-", saga["estado"] if saga else "inexistente")


# ------------------------------------------------------------------ manejadores
def pedido_creado(db, sobre):
    d = sobre["datos"]
    saga_id = uuid.uuid5(NS_SAGA, d["pedido_id"])
    if not db.execute(
            "INSERT INTO sagas (saga_id, pedido_id, estado, datos) VALUES (%s, %s, 'ASIGNANDO_VEHICULO', %s)"
            " ON CONFLICT (pedido_id) DO NOTHING",
            (saga_id, d["pedido_id"],
             Jsonb({"cliente": d["cliente"], "zona": d["zona"], "total": d["total"]}))).rowcount:
        return
    db.execute("INSERT INTO saga_transiciones (saga_id, desde, hacia, causa) VALUES (%s, NULL, 'ASIGNANDO_VEHICULO', 'PedidoCreado')",
               (saga_id,))
    comando(db, {"saga_id": saga_id, "pedido_id": d["pedido_id"]}, "rastreo", "AsignarVehiculo",
            {"pedido_id": d["pedido_id"], "zona": d["zona"]})



def vehiculo_asignado(db, sobre):
    saga = cargar(db, sobre["pedido_id"])
    if saga and saga["estado"] == "ASIGNANDO_VEHICULO":
        transicion(db, saga, "FACTURANDO", "VehiculoAsignado", vehiculo_id=sobre["datos"]["vehiculo_id"])
        comando(db, saga, "facturacion", "EmitirFactura",
                {"pedido_id": str(saga["pedido_id"]), "cliente": saga["datos"]["cliente"],
                 "total": saga["datos"]["total"]})
    elif saga and saga["estado"] in ("CANCELANDO", "CANCELADO"):
        # Llegó tarde (la saga ya expiró): compensar la reserva que sí se hizo
        db.execute("UPDATE sagas SET compensaciones = array_append(compensaciones, 'LiberarVehiculo(tardio)')"
                   " WHERE saga_id = %s", (saga["saga_id"],))
        comando(db, saga, "rastreo", "LiberarVehiculo", {"pedido_id": str(saga["pedido_id"])})
    else:
        ignorar(saga, sobre)


def vehiculo_no_disponible(db, sobre):
    saga = cargar(db, sobre["pedido_id"])
    if saga and saga["estado"] == "ASIGNANDO_VEHICULO":
        motivo = f"SIN_VEHICULO en {sobre['datos']['zona']}"
        transicion(db, saga, "CANCELANDO", "VehiculoNoDisponible", "CancelarPedido", motivo=motivo)
        comando(db, saga, "pedidos", "CancelarPedido", {"pedido_id": str(saga["pedido_id"]), "motivo": motivo})
    else:
        ignorar(saga, sobre)


def factura_emitida(db, sobre):
    saga = cargar(db, sobre["pedido_id"])
    if saga and saga["estado"] == "FACTURANDO":
        transicion(db, saga, "CONFIRMANDO", "FacturaEmitida", factura_numero=sobre["datos"]["numero"])
        comando(db, saga, "pedidos", "ConfirmarPedido", {"pedido_id": str(saga["pedido_id"])})
    elif saga and saga["estado"] in ("COMPENSANDO_VEHICULO", "CANCELANDO", "CANCELADO"):
        # Factura emitida después del tiempo límite: compensarla
        db.execute("UPDATE sagas SET compensaciones = array_append(compensaciones, 'AnularFactura(tardia)')"
                   " WHERE saga_id = %s", (saga["saga_id"],))
        comando(db, saga, "facturacion", "AnularFactura", {"pedido_id": str(saga["pedido_id"])})
    else:
        ignorar(saga, sobre)


def factura_rechazada(db, sobre):
    saga = cargar(db, sobre["pedido_id"])
    if saga and saga["estado"] == "FACTURANDO":
        transicion(db, saga, "COMPENSANDO_VEHICULO", "FacturaRechazada", "LiberarVehiculo",
                   motivo=f"FACTURA_RECHAZADA: {sobre['datos']['motivo']}")
        comando(db, saga, "rastreo", "LiberarVehiculo", {"pedido_id": str(saga["pedido_id"])})
    else:
        ignorar(saga, sobre)


def vehiculo_liberado(db, sobre):
    saga = cargar(db, sobre["pedido_id"])
    if saga and saga["estado"] == "COMPENSANDO_VEHICULO":
        motivo = db.execute("SELECT motivo FROM sagas WHERE saga_id = %s", (saga["saga_id"],)).fetchone()[0]
        transicion(db, saga, "CANCELANDO", "VehiculoLiberado", "CancelarPedido")
        comando(db, saga, "pedidos", "CancelarPedido", {"pedido_id": str(saga["pedido_id"]), "motivo": motivo})
    else:
        ignorar(saga, sobre)


def factura_anulada(db, sobre):
    log.info("factura anulada (compensación tardía) para el pedido %s", sobre["pedido_id"])


def pedido_confirmado(db, sobre):
    saga = cargar(db, sobre["pedido_id"])
    if saga and saga["estado"] == "CONFIRMANDO":
        transicion(db, saga, "CONFIRMADO", "PedidoConfirmado")
    else:
        ignorar(saga, sobre)


def pedido_cancelado(db, sobre):
    saga = cargar(db, sobre["pedido_id"])
    if saga and saga["estado"] == "CANCELANDO":
        transicion(db, saga, "CANCELADO", "PedidoCancelado")
    else:
        ignorar(saga, sobre)


# ------------------------------------------------------------------ tiempo límite
def barrido():
    """Compensa las sagas detenidas en un paso cuyo comando no obtuvo respuesta
    (p. ej. EmitirFactura agotó sus reintentos y quedó en la DLQ)."""
    while True:
        time.sleep(15)
        with pool.connection() as db, db.transaction():
            filas = db.execute(
                "SELECT saga_id, pedido_id, estado, datos, vehiculo_id FROM sagas"
                " WHERE estado IN ('ASIGNANDO_VEHICULO', 'FACTURANDO')"
                "   AND actualizada_en < clock_timestamp() - make_interval(secs => %s)"
                " ORDER BY actualizada_en LIMIT 200 FOR UPDATE SKIP LOCKED",
                (TIEMPO_LIMITE_S,)).fetchall()
            for f in filas:
                saga = {"saga_id": f[0], "pedido_id": f[1], "estado": f[2], "datos": f[3], "vehiculo_id": f[4]}
                pid = str(saga["pedido_id"])
                if saga["estado"] == "ASIGNANDO_VEHICULO":
                    motivo = "TIEMPO_AGOTADO en rastreo"
                    transicion(db, saga, "CANCELANDO", "TiempoAgotado", "CancelarPedido", motivo=motivo)
                    comando(db, saga, "pedidos", "CancelarPedido", {"pedido_id": pid, "motivo": motivo})
                else:
                    transicion(db, saga, "COMPENSANDO_VEHICULO", "TiempoAgotado", "LiberarVehiculo",
                               motivo="TIEMPO_AGOTADO en facturacion")
                    comando(db, saga, "rastreo", "LiberarVehiculo", {"pedido_id": pid})
            if filas:
                log.warning("barrido: %s sagas superaron %ss y se compensan", len(filas), TIEMPO_LIMITE_S)


if __name__ == "__main__":
    iniciar_metricas()
    servir_consultas({})          # solo /salud y /listo para las sondas (Tarea 7)
    iniciar_relevos()
    hilo(barrido, "barrido")
    consumir({
        "PedidoCreado": pedido_creado,
        "VehiculoAsignado": vehiculo_asignado,
        "VehiculoNoDisponible": vehiculo_no_disponible,
        "VehiculoLiberado": vehiculo_liberado,
        "FacturaEmitida": factura_emitida,
        "FacturaRechazada": factura_rechazada,
        "FacturaAnulada": factura_anulada,
        "PedidoConfirmado": pedido_confirmado,
        "PedidoCancelado": pedido_cancelado,
    })
