"""Catálogo de eventos y comandos del flujo de pedido (Tarea 5).

Fuente única de verdad: genera un esquema JSON (Draft 2020-12) por mensaje en
catalogo/esquemas/<Tipo>.v<version>.json y la tabla catalogo/CATALOGO.md.
Los servicios validan cada mensaje que publican y cada mensaje que reciben
contra estos esquemas; un mensaje que no valida va directo a la DLQ.

    python generar_catalogo.py
"""
import json
import pathlib

AQUI = pathlib.Path(__file__).parent
UUID = {"type": "string", "format": "uuid",
        "pattern": "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"}
TEXTO = {"type": "string", "minLength": 1, "maxLength": 200}
DINERO = {"type": "number", "exclusiveMinimum": 0, "maximum": 1000000}
ZONA = {"type": "string", "enum": ["QUITO", "GUAYAQUIL", "CUENCA", "GALAPAGOS"]}

# (tipo, clase, version, productor, exchange, routing_key, consumidores, datos, requeridos, descripción)
MENSAJES = [
    ("PedidoCreado", "evento", 1, "pedidos", "logiandes.eventos", "pedidos.pedido_creado.v1",
     ["orquestador", "notificaciones"],
     {"pedido_id": UUID, "cliente": TEXTO, "zona": ZONA, "total": DINERO},
     ["pedido_id", "cliente", "zona", "total"],
     "Se registró un pedido (inicia la SAGA)."),
    ("PedidoConfirmado", "evento", 1, "pedidos", "logiandes.eventos", "pedidos.pedido_confirmado.v1",
     ["orquestador", "rastreo", "notificaciones"],
     {"pedido_id": UUID}, ["pedido_id"],
     "El pedido quedó confirmado (fin con éxito)."),
    ("PedidoCancelado", "evento", 1, "pedidos", "logiandes.eventos", "pedidos.pedido_cancelado.v1",
     ["orquestador", "notificaciones"],
     {"pedido_id": UUID, "motivo": TEXTO}, ["pedido_id", "motivo"],
     "El pedido quedó cancelado (fin por compensación)."),
    ("VehiculoAsignado", "evento", 1, "rastreo", "logiandes.eventos", "rastreo.vehiculo_asignado.v1",
     ["orquestador"], {"pedido_id": UUID, "vehiculo_id": TEXTO}, ["pedido_id", "vehiculo_id"],
     "Se reservó capacidad de un vehículo para el pedido."),
    ("VehiculoNoDisponible", "evento", 1, "rastreo", "logiandes.eventos", "rastreo.vehiculo_no_disponible.v1",
     ["orquestador"], {"pedido_id": UUID, "zona": ZONA}, ["pedido_id", "zona"],
     "Fallo de negocio: no hay vehículo en la zona."),
    ("VehiculoLiberado", "evento", 1, "rastreo", "logiandes.eventos", "rastreo.vehiculo_liberado.v1",
     ["orquestador"], {"pedido_id": UUID, "vehiculo_id": {"type": ["string", "null"]}}, ["pedido_id"],
     "Compensación aplicada: se liberó la reserva del vehículo."),
    ("FacturaEmitida", "evento", 1, "facturacion", "logiandes.eventos", "facturacion.factura_emitida.v1",
     ["orquestador"], {"pedido_id": UUID, "numero": TEXTO, "total": DINERO}, ["pedido_id", "numero", "total"],
     "Se emitió la factura electrónica del pedido."),
    ("FacturaRechazada", "evento", 1, "facturacion", "logiandes.eventos", "facturacion.factura_rechazada.v1",
     ["orquestador"], {"pedido_id": UUID, "motivo": TEXTO}, ["pedido_id", "motivo"],
     "Fallo de negocio: el cliente no puede ser facturado."),
    ("FacturaAnulada", "evento", 1, "facturacion", "logiandes.eventos", "facturacion.factura_anulada.v1",
     ["orquestador"], {"pedido_id": UUID, "numero": {"type": ["string", "null"]}}, ["pedido_id"],
     "Compensación aplicada: se anuló una factura emitida tarde."),
    ("AsignarVehiculo", "comando", 1, "orquestador", "logiandes.comandos", "rastreo",
     ["rastreo"], {"pedido_id": UUID, "zona": ZONA}, ["pedido_id", "zona"],
     "Paso 1 de la SAGA: reservar vehículo."),
    ("EmitirFactura", "comando", 1, "orquestador", "logiandes.comandos", "facturacion",
     ["facturacion"], {"pedido_id": UUID, "cliente": TEXTO, "total": DINERO}, ["pedido_id", "cliente", "total"],
     "Paso 2 de la SAGA: facturar."),
    ("ConfirmarPedido", "comando", 1, "orquestador", "logiandes.comandos", "pedidos",
     ["pedidos"], {"pedido_id": UUID}, ["pedido_id"],
     "Paso 3 de la SAGA: confirmar el pedido."),
    ("LiberarVehiculo", "comando", 1, "orquestador", "logiandes.comandos", "rastreo",
     ["rastreo"], {"pedido_id": UUID}, ["pedido_id"],
     "Compensación de AsignarVehiculo."),
    ("AnularFactura", "comando", 1, "orquestador", "logiandes.comandos", "facturacion",
     ["facturacion"], {"pedido_id": UUID}, ["pedido_id"],
     "Compensación de EmitirFactura (factura que llegó después del tiempo límite)."),
    ("CancelarPedido", "comando", 1, "orquestador", "logiandes.comandos", "pedidos",
     ["pedidos"], {"pedido_id": UUID, "motivo": TEXTO}, ["pedido_id", "motivo"],
     "Compensación de la creación del pedido (cierra la SAGA como CANCELADO)."),
]


def esquema(tipo, clase, version, productor, datos, requeridos, descripcion):
    return {
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        "$id": f"https://logiandes.local/esquemas/{tipo}.v{version}.json",
        "title": f"{tipo} v{version}",
        "description": f"{clase.capitalize()} · {descripcion}",
        "type": "object",
        "additionalProperties": False,
        "required": ["tipo", "version", "id", "pedido_id", "ocurrido_en", "emisor", "datos"],
        "properties": {
            "tipo": {"const": tipo},
            "version": {"const": version},
            "id": {**UUID, "description": "Igual al message_id AMQP; clave de idempotencia"},
            "saga_id": {"anyOf": [UUID, {"type": "null"}]},
            "pedido_id": UUID,
            "ocurrido_en": {"type": "string", "format": "date-time"},
            "emisor": {"const": productor},
            "datos": {"type": "object", "additionalProperties": False,
                      "required": requeridos, "properties": datos},
        },
    }


def main():
    destino = AQUI / "esquemas"
    destino.mkdir(exist_ok=True)
    filas = []
    for (tipo, clase, ver, prod, exch, rk, cons, datos, req, desc) in MENSAJES:
        (destino / f"{tipo}.v{ver}.json").write_text(
            json.dumps(esquema(tipo, clase, ver, prod, datos, req, desc), indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8")
        filas.append(f"| {tipo} | {clase} | v{ver} | {prod} | `{exch}` / `{rk}` | {', '.join(cons)} | "
                     f"{', '.join(req)} | {desc} |")
    md = ["# Catálogo de eventos y comandos · flujo de pedido",
          "",
          "Generado por `generar_catalogo.py`; no editar a mano. Cada mensaje viaja en un sobre común",
          "(`tipo`, `version`, `id` = message_id AMQP, `saga_id`, `pedido_id`, `ocurrido_en`, `emisor`, `datos`)",
          "y se valida contra `esquemas/<Tipo>.v<version>.json`. Un cambio incompatible crea una versión nueva",
          "(`.v2`) con su propia clave de enrutamiento; los consumidores migran antes de retirar la v1.",
          "",
          "| Mensaje | Clase | Versión | Productor | Exchange / clave | Consumidores | Campos de `datos` | Significado |",
          "|---|---|---|---|---|---|---|---|", *filas, ""]
    (AQUI / "CATALOGO.md").write_text("\n".join(md), encoding="utf-8")
    print(f"{len(MENSAJES)} esquemas generados")


if __name__ == "__main__":
    main()
