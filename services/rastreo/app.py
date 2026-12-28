"""Servicio de rastreo (consumidor): flota, reservas de vehículo y seguimiento.

Comandos: AsignarVehiculo (paso de la SAGA) y LiberarVehiculo (su compensación).
Evento:   PedidoConfirmado -> abre el seguimiento del despacho.
"""
import uuid

from comun.plataforma import iniciar_metricas, iniciar_relevos, consumir, evento, log, pool, servir_consultas


def asignar(db, sobre):
    pid, zona = sobre["datos"]["pedido_id"], sobre["datos"]["zona"]
    previa = db.execute("SELECT vehiculo_id FROM asignaciones WHERE pedido_id = %s AND estado = 'ASIGNADA'",
                        (pid,)).fetchone()
    if previa:   # idempotencia de negocio (comando repetido con otro message_id)
        return evento(db, "vehiculo_asignado", "VehiculoAsignado", pid,
                      {"pedido_id": pid, "vehiculo_id": previa[0]}, sobre["saga_id"])
    # SKIP LOCKED: consumidores en paralelo toman vehículos distintos en vez de
    # esperar el bloqueo del mismo (hallazgo de la corrida 1 del Paso 5). Si todos
    # están bloqueados, se espera el bloqueo para no informar «no disponible» en falso.
    consulta = ("SELECT id FROM vehiculos WHERE zona = %s AND asignados < capacidad"
                " ORDER BY asignados, id LIMIT 1 FOR UPDATE")
    v = (db.execute(consulta + " SKIP LOCKED", (zona,)).fetchone()
         or db.execute(consulta, (zona,)).fetchone())
    if not v:
        log.info("sin vehículo en %s para el pedido %s", zona, pid)
        return evento(db, "vehiculo_no_disponible", "VehiculoNoDisponible", pid,
                      {"pedido_id": pid, "zona": zona}, sobre["saga_id"])
    db.execute("UPDATE vehiculos SET asignados = asignados + 1 WHERE id = %s", (v[0],))
    db.execute("INSERT INTO asignaciones (pedido_id, vehiculo_id, estado) VALUES (%s, %s, 'ASIGNADA')", (pid, v[0]))
    evento(db, "vehiculo_asignado", "VehiculoAsignado", pid, {"pedido_id": pid, "vehiculo_id": v[0]}, sobre["saga_id"])


def liberar(db, sobre):
    pid = sobre["datos"]["pedido_id"]
    f = db.execute("UPDATE asignaciones SET estado = 'LIBERADA', liberada_en = clock_timestamp()"
                   " WHERE pedido_id = %s AND estado = 'ASIGNADA' RETURNING vehiculo_id", (pid,)).fetchone()
    if f:
        db.execute("UPDATE vehiculos SET asignados = asignados - 1 WHERE id = %s", (f[0],))
    # La compensación es idempotente: si no había reserva, igual se informa «liberado»
    evento(db, "vehiculo_liberado", "VehiculoLiberado", pid,
           {"pedido_id": pid, "vehiculo_id": f[0] if f else None}, sobre["saga_id"])


def abrir_seguimiento(db, sobre):
    db.execute("INSERT INTO seguimientos (pedido_id, estado) VALUES (%s, 'PENDIENTE_DE_DESPACHO')",
               (sobre["datos"]["pedido_id"],))


def consultar_seguimiento(resto):
    """GET /seguimiento/<pedido_id> (Tarea 6): solo la invoca el servicio de pedidos."""
    try:
        pid = uuid.UUID(resto.strip("/"))
    except ValueError:
        return 400, {"error": "id inválido"}
    with pool.connection() as db:
        a = db.execute("SELECT vehiculo_id, estado FROM asignaciones WHERE pedido_id = %s"
                       " ORDER BY asignada_en DESC LIMIT 1", (pid,)).fetchone()
        s = db.execute("SELECT estado FROM seguimientos WHERE pedido_id = %s", (pid,)).fetchone()
    if not a and not s:
        return 404, {"error": "sin seguimiento"}
    return 200, {"pedido_id": str(pid), "vehiculo_id": a[0] if a else None,
                 "asignacion": a[1] if a else None, "seguimiento": s[0] if s else None}


if __name__ == "__main__":
    iniciar_metricas()
    iniciar_relevos()
    servir_consultas({"/seguimiento/": consultar_seguimiento})
    consumir({"AsignarVehiculo": asignar, "LiberarVehiculo": liberar, "PedidoConfirmado": abrir_seguimiento})
