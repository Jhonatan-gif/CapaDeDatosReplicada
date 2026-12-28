"""Servicio de pedidos (productor).

- API HTTP POST /pedidos: inserta el pedido y su evento PedidoCreado en la
  outbox EN LA MISMA TRANSACCIÓN (sin escritura dual base de datos + broker).
- Relevo: publica la outbox con confirmaciones del broker.
- Consumidor de comandos de la SAGA: ConfirmarPedido y CancelarPedido.
"""
import json
import os
import urllib.error
import urllib.parse
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from comun.plataforma import (MedirHTTP, consumir, evento, hilo, iniciar_metricas, iniciar_relevos, log, pool,
                              responder_json)

ZONAS = {"QUITO", "GUAYAQUIL", "CUENCA", "GALAPAGOS"}
# Tarea 6: consultas internas a otros servicios, siempre a través de la malla (mTLS)
FACTURACION_URL = os.environ.get("FACTURACION_URL", "http://facturacion:8080")
RASTREO_URL = os.environ.get("RASTREO_URL", "http://rastreo:8080")


def crear_pedido(cliente, zona, total, direccion=None, observaciones=None, creado_por=None):
    pedido_id = uuid.uuid4()
    with pool.connection() as db, db.transaction():
        db.execute(
            "INSERT INTO pedidos (id, cliente, zona, total, estado, direccion, observaciones, creado_por)"
            " VALUES (%s, %s, %s, %s, 'PENDIENTE', %s, %s, %s)",
            (pedido_id, cliente, zona, total, direccion, observaciones, creado_por))
        evento(db, "pedido_creado", "PedidoCreado", pedido_id,
               {"pedido_id": str(pedido_id), "cliente": cliente, "zona": zona, "total": total})
    return pedido_id


def consultar_interno(url):
    """GET a otro servicio de la malla; devuelve (código, cuerpo)."""
    try:
        with urllib.request.urlopen(url, timeout=3) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:   # 403 de la política de Istio, 404, etc.
        return e.code, {"error": f"el servicio interno respondió {e.code}"}
    except (urllib.error.URLError, OSError) as e:
        log.warning("consulta interna fallida %s: %r", url, e)
        return 503, {"error": "servicio interno no disponible"}


class Api(MedirHTTP, BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):   # sin registro por petición (50/s); el borde y la malla registran
        pass

    def _responder(self, codigo, cuerpo):
        responder_json(self, codigo, cuerpo)

    def _pedido(self, pid_texto):
        try:
            pid = uuid.UUID(pid_texto)
        except ValueError:
            return self._responder(400, {"error": "id inválido"})
        with pool.connection() as db:
            f = db.execute("SELECT estado, motivo, cliente, zona, total, direccion, observaciones, creado_por"
                           " FROM pedidos WHERE id = %s", (pid,)).fetchone()
        if not f:
            return self._responder(404, {"error": "no existe"})
        return self._responder(200, {"pedido_id": str(pid), "estado": f[0], "motivo": f[1], "cliente": f[2],
                                     "zona": f[3], "total": float(f[4]), "direccion": f[5],
                                     "observaciones": f[6], "creado_por": f[7]})

    # /salud, /listo y la medición de cada solicitud: MedirHTTP (Tarea 7)
    def do_GET(self):
        self._medir("GET", self._get)

    def do_POST(self):
        self._medir("POST", self._post)

    def _get(self):
        url = urllib.parse.urlsplit(self.path)
        partes = [x for x in url.path.split("/") if x]
        if partes == ["pedidos"]:                       # GET /pedidos?id=<uuid>
            ids = urllib.parse.parse_qs(url.query).get("id")
            if not ids:
                return self._responder(400, {"error": "falta el parámetro id"})
            return self._pedido(ids[0])
        if len(partes) == 2 and partes[0] == "pedidos":  # GET /pedidos/<uuid>
            return self._pedido(partes[1])
        if len(partes) == 3 and partes[0] == "pedidos" and partes[2] in ("factura", "seguimiento"):
            try:
                pid = uuid.UUID(partes[1])
            except ValueError:
                return self._responder(400, {"error": "id inválido"})
            destino = (f"{FACTURACION_URL}/facturas/{pid}" if partes[2] == "factura"
                       else f"{RASTREO_URL}/seguimiento/{pid}")
            return self._responder(*consultar_interno(destino))
        self._responder(404, {"error": "ruta"})

    def _post(self):
        if self.path != "/pedidos":
            return self._responder(404, {"error": "ruta"})
        try:
            n = int(self.headers.get("Content-Length", "0"))
            p = json.loads(self.rfile.read(n))
            cliente, zona, total = str(p["cliente"])[:200], str(p["zona"]), round(float(p["total"]), 2)
            direccion = str(p["direccion"])[:300] if p.get("direccion") else None
            observaciones = str(p["observaciones"])[:500] if p.get("observaciones") else None
            if zona not in ZONAS or total <= 0 or not cliente:
                raise ValueError
        except (ValueError, KeyError, TypeError):
            return self._responder(400, {"error": "pedido inválido"})
        # Identidad del llamador: cabecera que pone el sidecar de Istio DESPUÉS de validar el JWT
        # (RequestAuthentication.outputClaimToHeaders); el borde borra cualquier x-jwt-* entrante.
        creado_por = self.headers.get("x-jwt-usuario") or self.headers.get("x-jwt-cliente")
        try:
            pid = crear_pedido(cliente, zona, total, direccion, observaciones, creado_por)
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
    iniciar_metricas()
    iniciar_relevos()
    hilo(lambda: consumir({"ConfirmarPedido": confirmar, "CancelarPedido": cancelar}), "consumidor")
    servidor = ThreadingHTTPServer(("0.0.0.0", 8080), Api)
    servidor.daemon_threads = True
    log.info("API de pedidos escuchando en :8080")
    servidor.serve_forever()
