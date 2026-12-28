"""Biblioteca común de los servicios de LogiAndes (Tarea 5).

- Conexión AMQP sobre TLS a los tres nodos RabbitMQ con reconexión.
- Pool de conexiones a PostgreSQL (Patroni vía HAProxy, TLS verify-full).
- Validación de cada mensaje contra el catálogo de esquemas JSON.
- Outbox transaccional: `encolar()` escribe el mensaje en la tabla outbox dentro
  de la transacción de negocio; `Relevo` lo publica con confirmaciones del broker
  y solo entonces marca `enviado_en`.
- Consumidor idempotente: registra el message_id en `mensajes_procesados` en la
  MISMA transacción que el efecto de negocio y confirma (ack) después del commit.
  Errores transitorios -> colas de reintento 5 s / 30 s / 2 min -> DLQ.
- Tarea 7: métricas Prometheus en :9464 (duración HTTP, mensajes procesados, consumidores
  conectados), sondas /salud (vida, sin dependencias externas) y /listo (disponibilidad), y
  latencia del sistema externo simulada (SRI, correo) FUERA de la transacción.
"""
import datetime as dt
import json
import logging
import os
import pathlib
import random
import ssl
import threading
import time
import uuid

import jsonschema
import pika
import pika.exceptions
import psycopg
from psycopg.types.json import Jsonb
from psycopg_pool import ConnectionPool, PoolTimeout
from prometheus_client import Counter, Gauge, Histogram, start_http_server

SERVICIO = os.environ["SERVICIO"]
COLA = f"{SERVICIO}.entrada"
PREFETCH = int(os.environ.get("PREFETCH", "20"))
REINTENTOS = ["5s", "30s", "2m"]          # colas de espera con TTL creciente
PROB_DUPLICAR = float(os.environ.get("PROB_DUPLICAR", "0"))  # inyección de duplicados en el relevo
# Tarea 7: tiempo de respuesta del sistema externo que invoca el consumidor (SRI, proveedor de
# correo, optimizador de rutas). Se simula con una espera ANTES de abrir la transacción, para
# no retener una conexión de PostgreSQL mientras se espera a un tercero.
LATENCIA_EXTERNA_S = float(os.environ.get("LATENCIA_EXTERNA_MS", "0")) / 1000

# ------------------------------------------------------------------ métricas (Tarea 7)
_BUCKETS = (.005, .01, .025, .05, .1, .2, .3, .4, .6, .8, 1, 2, 5)
HTTP_DURACION = Histogram("http_server_request_duration_seconds",
                          "Duración de las solicitudes HTTP atendidas por el servicio",
                          ["method", "route", "code"], buckets=_BUCKETS)
MENSAJES = Counter("logiandes_mensajes_procesados", "Mensajes procesados por el consumidor",
                   ["tipo", "resultado"])
DURACION_MENSAJE = Histogram("logiandes_mensaje_duracion_seconds",
                             "Tiempo de proceso de un mensaje (incluye la llamada externa)", buckets=_BUCKETS)
CONSUMIDORES_CONECTADOS = Gauge("logiandes_consumidores_conectados",
                                "Consumidores AMQP con basic_consume activo en este Pod")
_estado = {"consume": False, "conectados": 0}
_estado_lock = threading.Lock()


def _conectados(delta):
    with _estado_lock:
        _estado["conectados"] += delta
        CONSUMIDORES_CONECTADOS.set(_estado["conectados"])


def iniciar_metricas(puerto=int(os.environ.get("PUERTO_METRICAS", "9464"))):
    start_http_server(puerto)
    log.info("métricas Prometheus en :%s/metrics", puerto)

logging.basicConfig(
    level=logging.INFO,
    format=f"%(asctime)s {SERVICIO} %(threadName)s %(levelname)s %(message)s",
)
log = logging.getLogger(SERVICIO)
logging.getLogger("pika").setLevel(logging.WARNING)


def _secreto(var):
    with open(os.environ[var], encoding="utf-8") as f:
        return f.read().strip()


# ------------------------------------------------------------------ esquemas
_ESQUEMAS = {}
for _p in pathlib.Path(os.environ.get("CATALOGO", "/catalogo")).glob("*.json"):
    _e = json.loads(_p.read_text(encoding="utf-8"))
    _ESQUEMAS[(_e["properties"]["tipo"]["const"], _e["properties"]["version"]["const"])] = \
        jsonschema.Draft202012Validator(_e, format_checker=jsonschema.FormatChecker())


class MensajeInvalido(Exception):
    """El mensaje no cumple el contrato: no se reintenta, va a la DLQ."""


class ErrorTransitorio(Exception):
    """Fallo pasajero (dependencia caída, timeout): se reintenta con espera."""


def validar(sobre):
    if not isinstance(sobre, dict):
        raise MensajeInvalido("el cuerpo no es un objeto JSON")
    v = _ESQUEMAS.get((sobre.get("tipo"), sobre.get("version")))
    if v is None:
        raise MensajeInvalido(f"tipo/versión desconocidos: {sobre.get('tipo')} v{sobre.get('version')}")
    errores = sorted(v.iter_errors(sobre), key=lambda e: list(e.path))
    if errores:
        raise MensajeInvalido("; ".join(e.message for e in errores[:3]))


# ------------------------------------------------------------------ PostgreSQL
pool = ConnectionPool(
    conninfo=(
        f"host={os.environ.get('PGHOST', 'haproxy')} port={os.environ.get('PGPORT', '5432')} "
        f"dbname=logiandes user=svc_{SERVICIO} sslmode=verify-full "
        f"sslrootcert={os.environ.get('PG_CA', '/certs/pg-ca.crt')} "
        f"application_name={SERVICIO} connect_timeout=5"
    ),
    kwargs={"autocommit": True, "password": _secreto("PG_PASSWORD_FILE")},
    min_size=1, max_size=int(os.environ.get("PG_POOL_MAX", str(
        int(os.environ.get("CONSUMIDORES", "1")) + int(os.environ.get("RELEVOS", "1")) + 2))),
    open=True, timeout=30,
)


# ------------------------------------------------------------------ RabbitMQ
def _parametros(rol):
    ctx = ssl.create_default_context(cafile=os.environ.get("RABBIT_CA", "/certs/rabbit-ca.crt"))
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    hosts = os.environ.get("RABBIT_HOSTS", "rabbit1,rabbit2,rabbit3").split(",")
    random.shuffle(hosts)   # reparte las conexiones entre los nodos
    cred = pika.PlainCredentials(f"svc-{SERVICIO}", _secreto("RABBIT_PASSWORD_FILE"))
    return [
        pika.ConnectionParameters(
            host=h, port=5671, virtual_host="logiandes", credentials=cred,
            ssl_options=pika.SSLOptions(ctx, server_hostname=h),
            heartbeat=20, blocked_connection_timeout=60,
            connection_attempts=1, socket_timeout=5,
            client_properties={"connection_name": f"{SERVICIO}-{rol}"},
        )
        for h in hosts
    ]


def conectar(rol):
    espera = 1
    while True:
        try:
            c = pika.BlockingConnection(_parametros(rol))
            log.info("conectado a RabbitMQ (%s) en %s", rol, c._impl.params.host)
            return c
        except pika.exceptions.AMQPError as e:
            log.warning("sin conexión a RabbitMQ (%s): %r; reintento en %ss", rol, e, espera)
            time.sleep(espera)
            espera = min(espera * 2, 10)


def _propiedades(message_id, tipo, headers=None):
    return pika.BasicProperties(
        content_type="application/json", delivery_mode=pika.DeliveryMode.Persistent,
        message_id=str(message_id), type=tipo, app_id=SERVICIO,
        timestamp=int(time.time()), headers=headers or {},
    )


# ------------------------------------------------------------------ outbox
def encolar(db, exchange, routing_key, tipo, pedido_id, datos, saga_id=None, version=1):
    """Escribe un evento/comando en la outbox, en la transacción abierta de `db`."""
    mid = uuid.uuid4()
    sobre = {
        "tipo": tipo, "version": version, "id": str(mid),
        "saga_id": str(saga_id) if saga_id else None, "pedido_id": str(pedido_id),
        "ocurrido_en": dt.datetime.now(dt.timezone.utc).isoformat(),
        "emisor": SERVICIO, "datos": datos,
    }
    validar(sobre)   # nunca publicar algo que el consumidor rechazaría
    db.execute(
        "INSERT INTO outbox (message_id, exchange, routing_key, tipo, version, saga_id, pedido_id, cuerpo)"
        " VALUES (%s, %s, %s, %s, %s, %s, %s, %s)",
        (mid, exchange, routing_key, tipo, version, saga_id, pedido_id, Jsonb(sobre)),
    )
    return mid


def evento(db, nombre_rk, tipo, pedido_id, datos, saga_id=None):
    return encolar(db, "logiandes.eventos", f"{SERVICIO}.{nombre_rk}.v1", tipo, pedido_id, datos, saga_id)


class Relevo(threading.Thread):
    """Publica la outbox con confirmaciones del broker (at-least-once)."""

    def __init__(self, lote=50, nombre="relevo"):
        super().__init__(name=nombre, daemon=True)
        self.lote = lote

    def run(self):
        while True:
            conexion = None
            try:
                conexion = conectar("relevo")
                canal = conexion.channel()
                canal.confirm_delivery()      # basic_publish espera el ack del broker
                while True:
                    if not self._ciclo(canal):
                        conexion.sleep(0.1)   # atiende heartbeats mientras espera
            except Exception as e:            # noqa: BLE001 — se reconecta ante cualquier fallo
                log.warning("relevo interrumpido: %r; las filas no marcadas se reenviarán", e)
                time.sleep(1)
            finally:
                try:
                    if conexion and conexion.is_open:
                        conexion.close()
                except Exception:             # noqa: BLE001
                    pass

    def _ciclo(self, canal):
        with pool.connection() as db, db.transaction():
            filas = db.execute(
                "SELECT id, message_id, exchange, routing_key, tipo, cuerpo FROM outbox"
                " WHERE enviado_en IS NULL ORDER BY id LIMIT %s FOR UPDATE SKIP LOCKED",
                (self.lote,),
            ).fetchall()
            if not filas:
                return False
            for (_id, mid, exch, rk, tipo, cuerpo) in filas:
                cuerpo_b = json.dumps(cuerpo, ensure_ascii=False).encode()
                veces = 2 if PROB_DUPLICAR and random.random() < PROB_DUPLICAR else 1
                for _ in range(veces):
                    # mandatory=True: si no hay cola enlazada el broker lo devuelve
                    # (UnroutableError) y la transacción no marca la fila como enviada.
                    canal.basic_publish(exch, rk, cuerpo_b, _propiedades(mid, tipo), mandatory=True)
                if veces == 2:
                    log.info("duplicado deliberado publicado: %s %s", tipo, mid)
                db.execute(
                    "UPDATE outbox SET enviado_en = clock_timestamp(), publicaciones = publicaciones + %s"
                    " WHERE id = %s", (veces, _id))
            return True


def iniciar_relevos():
    """RELEVOS hilos de relevo en paralelo. FOR UPDATE SKIP LOCKED reparte las filas
    sin que dos hilos publiquen la misma; el orden global entre lotes no se garantiza
    (la máquina de estados no depende de él: un evento fuera de estado se ignora)."""
    for i in range(int(os.environ.get("RELEVOS", "1"))):
        Relevo(nombre=f"relevo-{i + 1}").start()


# ------------------------------------------------------------------ consumidor
def consumir(manejadores):
    """Arranca CONSUMIDORES consumidores en competencia sobre <servicio>.entrada
    (cada uno con su conexión, su canal y su prefetch)."""
    n = int(os.environ.get("CONSUMIDORES", "1"))
    _estado["consume"] = True
    for i in range(1, n):
        threading.Thread(target=_bucle_consumidor, args=(manejadores,), name=f"consumidor-{i + 1}",
                         daemon=True).start()
    threading.current_thread().name = "consumidor-1"
    _bucle_consumidor(manejadores)


def _bucle_consumidor(manejadores):
    while True:
        conexion = None
        conectado = False
        try:
            conexion = conectar("consumidor")
            canal = conexion.channel()
            canal.basic_qos(prefetch_count=PREFETCH)   # prefetch acotado
            canal_pub = conexion.channel()
            canal_pub.confirm_delivery()

            def al_recibir(ch, entrega, props, cuerpo):
                _procesar(ch, canal_pub, entrega, props, cuerpo, manejadores)

            canal.basic_consume(COLA, al_recibir, auto_ack=False)
            log.info("consumiendo %s (prefetch=%s)", COLA, PREFETCH)
            _conectados(+1)
            conectado = True
            canal.start_consuming()
        except Exception as e:                # noqa: BLE001
            log.warning("consumidor interrumpido: %r; reconectando", e)
            time.sleep(1)
        finally:
            if conectado:
                _conectados(-1)
            try:
                if conexion and conexion.is_open:
                    conexion.close()
            except Exception:                 # noqa: BLE001
                pass


def _procesar(ch, canal_pub, entrega, props, cuerpo, manejadores):
    tag = entrega.delivery_tag
    # 1. Contrato: JSON válido, esquema del catálogo y message_id coherente
    try:
        sobre = json.loads(cuerpo)
        validar(sobre)
        if props.message_id != sobre["id"]:
            raise MensajeInvalido("message_id AMQP distinto del id del sobre")
        manejador = manejadores.get(sobre["tipo"])
        if manejador is None:
            raise MensajeInvalido(f"{SERVICIO} no maneja {sobre['tipo']}")
    except (ValueError, MensajeInvalido) as e:
        log.error("mensaje inválido -> DLQ (message_id=%s): %s", props.message_id, e)
        ch.basic_reject(tag, requeue=False)          # dead-lettering a <servicio>.dlq
        return

    mid = uuid.UUID(sobre["id"])
    inicio = time.perf_counter()
    resultado = "ok"
    try:
        # 1b. Llamada al sistema externo (simulada), fuera de la transacción
        if LATENCIA_EXTERNA_S:
            time.sleep(LATENCIA_EXTERNA_S * random.uniform(0.7, 1.3))
        # 2. Efecto de negocio + registro del message_id en UNA transacción
        with pool.connection() as db:
            with db.transaction():
                nuevo = db.execute(
                    "INSERT INTO mensajes_procesados (message_id, tipo, pedido_id) VALUES (%s, %s, %s)"
                    " ON CONFLICT DO NOTHING",
                    (mid, sobre["tipo"], sobre["pedido_id"]),
                ).rowcount
                if nuevo:
                    manejador(db, sobre)
            if not nuevo:
                # duplicado: no se repite el efecto; se deja constancia
                db.execute(
                    "INSERT INTO mensajes_duplicados (message_id, tipo, redelivered) VALUES (%s, %s, %s)",
                    (mid, sobre["tipo"], entrega.redelivered),
                )
                log.info("duplicado descartado: %s %s", sobre["tipo"], mid)
                resultado = "duplicado"
        # 3. ack solo después del commit
        ch.basic_ack(tag)
    except (ErrorTransitorio, psycopg.OperationalError, PoolTimeout) as e:
        resultado = "reintento"
        intento = int((props.headers or {}).get("x-intento", 0))
        if intento < len(REINTENTOS):
            espera = REINTENTOS[intento]
            cabeceras = dict(props.headers or {})
            cabeceras.update({"x-intento": intento + 1, "x-ultimo-error": str(e)[:200]})
            cabeceras.pop("x-death", None)
            canal_pub.basic_publish(
                "logiandes.reintentos", f"{SERVICIO}.{espera}", cuerpo,
                _propiedades(props.message_id, props.type, cabeceras), mandatory=True)
            ch.basic_ack(tag)   # la copia ya está confirmada en la cola de espera
            log.warning("error transitorio en %s %s (intento %s): %s -> reintento en %s",
                        sobre["tipo"], mid, intento + 1, e, espera)
        else:
            log.error("reintentos agotados para %s %s: %s -> DLQ", sobre["tipo"], mid, e)
            ch.basic_reject(tag, requeue=False)
    except Exception:                                 # noqa: BLE001
        # Error no previsto: se devuelve a la cola; el delivery-limit de la cola
        # de quórum lo manda a la DLQ si se repite (mensaje «veneno»).
        resultado = "error"
        log.exception("error no previsto en %s %s; nack con reencolado", sobre["tipo"], mid)
        ch.basic_nack(tag, requeue=True)
    finally:
        MENSAJES.labels(sobre["tipo"], resultado).inc()
        DURACION_MENSAJE.observe(time.perf_counter() - inicio)




# ------------------------------------------------------------------ utilidades
def hilo(objetivo, nombre):
    """Ejecuta `objetivo` en un hilo demonio que se reinicia si falla."""
    def bucle():
        while True:
            try:
                objetivo()
            except Exception:                         # noqa: BLE001
                log.exception("hilo %s falló; se reinicia", nombre)
                time.sleep(2)
    t = threading.Thread(target=bucle, name=nombre, daemon=True)
    t.start()
    return t


# ------------------------------------------------------------------ HTTP (Tarea 6)
def responder_json(manejador, codigo, cuerpo):
    datos = json.dumps(cuerpo, default=str).encode()
    manejador.send_response(codigo)
    manejador.send_header("Content-Type", "application/json")
    manejador.send_header("Content-Length", str(len(datos)))
    manejador.end_headers()
    manejador.wfile.write(datos)


def listo():
    """Sonda de disponibilidad: PostgreSQL responde (consulta trivial, 2 s como máximo) y, si el
    servicio consume, al menos un consumidor tiene basic_consume activo. NO se usa como sonda de
    vida: si la base de datos cae, reiniciar los Pods no la arregla. Un pool ocupado no cuenta
    como fallo (ver más abajo)."""
    if _estado["consume"] and _estado["conectados"] < 1:
        return 503, {"estado": "sin consumidores conectados a RabbitMQ"}
    try:
        with pool.connection(timeout=2) as db:
            db.execute("SELECT 1")
    except PoolTimeout:
        # Pool ocupado = la base responde pero todas las conexiones del Pod están en uso por la
        # carga. NO es motivo para sacar el Pod del balanceo: hacerlo concentra la carga en los
        # demás y los satura en cascada (hallazgo de la rampa de la Tarea 7, ADR 0008).
        return 200, {"estado": "listo (pool ocupado)", "consumidores": _estado["conectados"]}
    except Exception as e:                            # noqa: BLE001
        return 503, {"estado": f"base de datos no disponible: {type(e).__name__}"}
    return 200, {"estado": "listo", "consumidores": _estado["conectados"]}


def ruta_metrica(path):
    """Ruta sin identificadores, para que la etiqueta de la métrica tenga cardinalidad baja."""
    partes = [p for p in path.split("?")[0].split("/") if p]
    return "/" + "/".join(p if i == 0 or p in ("factura", "seguimiento") else "{id}" for i, p in enumerate(partes))


class MedirHTTP:
    """Mezcla para BaseHTTPRequestHandler: mide cada solicitud (excepto las sondas) en
    http_server_request_duration_seconds y responde /salud y /listo."""
    SONDAS = ("/salud", "/listo")

    def send_response(self, code, message=None):
        self._codigo = code
        super().send_response(code, message)

    def _medir(self, metodo, atender):
        ruta = self.path.split("?")[0]
        if ruta == "/salud":
            return responder_json(self, 200, {"estado": "ok"})
        if ruta == "/listo":
            return responder_json(self, *listo())
        inicio = time.perf_counter()
        self._codigo = 500
        try:
            atender()
        finally:
            HTTP_DURACION.labels(metodo, ruta_metrica(ruta), str(self._codigo)).observe(time.perf_counter() - inicio)


def servir_consultas(rutas, puerto=8080):
    """API interna de solo lectura (GET) dentro de la malla.

    `rutas` = {prefijo: funcion(resto_de_la_ruta) -> (codigo, cuerpo)}. La autenticación
    y la autorización NO están aquí: las aplica el sidecar de Istio (mTLS estricto y
    AuthorizationPolicy por identidad, k8s/seguridad/autorizacion.yaml).
    """
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    class Consultas(MedirHTTP, BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt, *args):
            pass                     # sin registro por petición: lo registra el sidecar

        def do_GET(self):
            self._medir("GET", self._get)

        def _get(self):
            for prefijo, funcion in rutas.items():
                if self.path.startswith(prefijo):
                    codigo, cuerpo = funcion(self.path[len(prefijo):])
                    return responder_json(self, codigo, cuerpo)
            responder_json(self, 404, {"error": "ruta"})

    servidor = ThreadingHTTPServer(("0.0.0.0", puerto), Consultas)
    servidor.daemon_threads = True
    hilo(servidor.serve_forever, "http")
    log.info("API interna de consultas en :%s (%s)", puerto, ", ".join(rutas))
