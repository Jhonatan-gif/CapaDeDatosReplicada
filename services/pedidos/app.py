"""Servicio de pedidos (productor).

- API HTTP POST /pedidos: inserta el pedido y su evento PedidoCreado en la
  outbox EN LA MISMA TRANSACCIÓN (sin escritura dual base de datos + broker).
- Relevo: publica la outbox con confirmaciones del broker.
- Consumidor de comandos de la SAGA: ConfirmarPedido y CancelarPedido.
"""
import json
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from comun.plataforma import iniciar_relevos, consumir, evento, hilo, log, pool

ZONAS = {"QUITO", "GUAYAQUIL", "CUENCA", "GALAPAGOS"}


def crear_pedido(cliente, zona, total):
    pedido_id = uuid.uuid4()
    with pool.connection() as db, db.transaction():
        db.execute(
            "INSERT INTO pedidos (id, cliente, zona, total, estado) VALUES (%s, %s, %s, %s, 'PENDIENTE')",
            (pedido_id, cliente, zona, total))
        evento(db, "pedido_creado", "PedidoCreado", pedido_id,
               {"pedido_id": str(pedido_id), "cliente": cliente, "zona": zona, "total": total})
    return pedido_id


class Api(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):   # sin registro por petición (50/s)
        pass

    def _responder(self, codigo, cuerpo):
        datos = json.dumps(cuerpo).encode()
        self.send_response(codigo)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(datos)))
        self.end_headers()
        self.wfile.write(datos)

    def do_GET(self):
        if self.path == "/salud":
            return self._responder(200, {"estado": "ok"})
        if self.path.startswith("/pedidos/"):
            try:
                pid = uuid.UUID(self.path.rsplit("/", 1)[1])
            except ValueError:
                return self._responder(400, {"error": "id inválido"})
            with pool.connection() as db:
                f = db.execute("SELECT estado, motivo FROM pedidos WHERE id = %s", (pid,)).fetchone()
            if not f:
                return self._responder(404, {"error": "no existe"})
            return self._responder(200, {"pedido_id": str(pid), "estado": f[0], "motivo": f[1]})
        self._responder(404, {"error": "ruta"})

    def do_POST(self):
        if self.path != "/pedidos":
            return self._responder(404, {"error": "ruta"})
        try:
            n = int(self.headers.get("Content-Length", "0"))
            p = json.loads(self.rfile.read(n))
            cliente, zona, total = str(p["cliente"])[:200], str(p["zona"]), round(float(p["total"]), 2)
            if zona not in ZONAS or total <= 0 or not cliente:
                raise ValueError
        except (ValueError, KeyError, TypeError):
            return self._responder(400, {"error": "pedido inválido"})
        try:
            pid = crear_pedido(cliente, zona, total)
        except Exception as e:      # noqa: BLE001 — base de datos no disponible
            log.warning("no se pudo registrar el pedido: %r", e)
            return self._responder(503, {"error": "no disponible"})
        self._responder(201, {"pedido_id": str(pid), "estado": "PENDIENTE"})


# --------------------------------------------------------------- comandos SAGA
def confirmar(db, sobre):
    pid = sobre["datos"]["pedido_id"]
    if db.execute("UPDATE pedidos SET estado = 'CONFIRMADO', actualizado_en = clock_timestamp()"
                  " WHERE id = %s AND estado = 'PENDIENTE'", (pid,)).rowcount:
        evento(db, "pedido_confirmado", "PedidoConfirmado", pid, {"pedido_id": pid}, sobre["saga_id"])
    else:
        log.warning("ConfirmarPedido ignorado: el pedido %s no está PENDIENTE", pid)


def cancelar(db, sobre):
    pid, motivo = sobre["datos"]["pedido_id"], sobre["datos"]["motivo"]
    if db.execute("UPDATE pedidos SET estado = 'CANCELADO', motivo = %s, actualizado_en = clock_timestamp()"
                  " WHERE id = %s AND estado = 'PENDIENTE'", (motivo, pid)).rowcount:
        evento(db, "pedido_cancelado", "PedidoCancelado", pid,
               {"pedido_id": pid, "motivo": motivo}, sobre["saga_id"])
    else:
        log.warning("CancelarPedido ignorado: el pedido %s no está PENDIENTE", pid)


if __name__ == "__main__":
    iniciar_relevos()
    hilo(lambda: consumir({"ConfirmarPedido": confirmar, "CancelarPedido": cancelar}), "consumidor")
    servidor = ThreadingHTTPServer(("0.0.0.0", 8080), Api)
    servidor.daemon_threads = True
    log.info("API de pedidos escuchando en :8080")
    servidor.serve_forever()
