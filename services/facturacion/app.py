"""Servicio de facturación (consumidor).

EmitirFactura (paso de la SAGA) y AnularFactura (compensación).
Fallos simulados para la prueba:
  - cliente «MOROSO-*»       -> fallo de NEGOCIO: FacturaRechazada (dispara la compensación)
  - cliente «RUC-SRI-CAIDO»  -> fallo TRANSITORIO permanente: 5 s -> 30 s -> 2 min -> DLQ
  - PROB_FALLO_TRANSITORIO    -> fallo transitorio aleatorio (se recupera con un reintento)
  - cliente «ERROR-NO-PREVISTO» -> defecto de código simulado: nack con reencolado hasta
                                 el delivery-limit de la cola de quórum -> DLQ
"""
import os
import random
import uuid

from comun.plataforma import ErrorTransitorio, consumir, evento, iniciar_metricas, iniciar_relevos, pool, servir_consultas

PROB_FALLO = float(os.environ.get("PROB_FALLO_TRANSITORIO", "0"))


def emitir(db, sobre):
    d = sobre["datos"]
    pid, cliente = d["pedido_id"], d["cliente"]
    if cliente.startswith("MOROSO"):
        return evento(db, "factura_rechazada", "FacturaRechazada", pid,
                      {"pedido_id": pid, "motivo": "cliente con cartera vencida"}, sobre["saga_id"])
    if cliente == "RUC-SRI-CAIDO":
        raise ErrorTransitorio("el servicio de autorización del SRI no responde (simulado)")
    if cliente == "ERROR-NO-PREVISTO":
        raise RuntimeError("defecto simulado en el cálculo de impuestos")
    if PROB_FALLO and random.random() < PROB_FALLO:
        raise ErrorTransitorio("tiempo de espera con el SRI agotado (aleatorio)")
    numero = db.execute(
        "INSERT INTO facturas (numero, pedido_id, cliente, total, estado)"
        " VALUES ('001-001-' || lpad(nextval('numero_factura')::text, 9, '0'), %s, %s, %s, 'EMITIDA')"
        " RETURNING numero", (pid, cliente, d["total"])).fetchone()[0]
    evento(db, "factura_emitida", "FacturaEmitida", pid,
           {"pedido_id": pid, "numero": numero, "total": d["total"]}, sobre["saga_id"])


def anular(db, sobre):
    pid = sobre["datos"]["pedido_id"]
    f = db.execute("UPDATE facturas SET estado = 'ANULADA', anulada_en = clock_timestamp()"
                   " WHERE pedido_id = %s AND estado = 'EMITIDA' RETURNING numero", (pid,)).fetchone()
    evento(db, "factura_anulada", "FacturaAnulada", pid,
           {"pedido_id": pid, "numero": f[0] if f else None}, sobre["saga_id"])


def consultar_factura(resto):
    """GET /facturas/<pedido_id> (Tarea 6): solo la invoca el servicio de pedidos."""
    try:
        pid = uuid.UUID(resto.strip("/"))
    except ValueError:
        return 400, {"error": "id inválido"}
    with pool.connection() as db:
        f = db.execute("SELECT numero, estado, total, emitida_en FROM facturas WHERE pedido_id = %s"
                       " ORDER BY emitida_en DESC LIMIT 1", (pid,)).fetchone()
    if not f:
        return 404, {"error": "sin factura"}
    return 200, {"pedido_id": str(pid), "numero": f[0], "estado": f[1], "total": float(f[2]), "emitida_en": f[3]}


if __name__ == "__main__":
    iniciar_metricas()
    iniciar_relevos()
    servir_consultas({"/facturas/": consultar_factura})
    consumir({"EmitirFactura": emitir, "AnularFactura": anular})
