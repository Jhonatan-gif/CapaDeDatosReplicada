"""Figuras del informe de la Tarea 5 (matplotlib).
Uso (en un contenedor con matplotlib):  python3 diagramas_t5.py <directorio-salida>
  figura1-topologia.png   exchanges, colas, bindings, reintentos y DLX
  figura2-saga.png        máquina de estados de la SAGA (orquestada)
  figura3-c4.png          diagrama C4 de contenedores actualizado
"""
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch

VINO, GRIS, AZUL, VERDE, AMBAR, ROJO = "#7B2432", "#5f6368", "#1a5fa8", "#2e7d32", "#b26a00", "#b3261e"
SALIDA = sys.argv[1] if len(sys.argv) > 1 else "."


def lienzo(w, h, xl, yl):
    fig, ax = plt.subplots(figsize=(w, h), dpi=200)
    ax.set_xlim(*xl); ax.set_ylim(*yl); ax.axis("off")
    return fig, ax


def caja(ax, x, y, w, h, texto, borde=GRIS, fondo="white", tam=6.8, peso="normal", ls="-", color_txt="#202124", lw=1.1):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.25,rounding_size=0.8", ec=borde, fc=fondo, lw=lw, ls=ls))
    if texto:
        ax.text(x + w / 2, y + h / 2, texto, ha="center", va="center", fontsize=tam, fontweight=peso,
                color=color_txt, linespacing=1.25)


def zona(ax, x, y, w, h, nombre, color):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.2,rounding_size=1.2", ec=color, fc=color + "0d", lw=1.2, ls="--"))
    ax.text(x + 0.8, y + h - 1.3, nombre, fontsize=7.0, fontweight="bold", color=color, va="center")


def flecha(ax, a, b, texto="", color=GRIS, rad=0.0, tam=5.9, desp=(0, 0), ls="-", lw=1.0):
    ax.add_patch(FancyArrowPatch(a, b, arrowstyle="-|>", mutation_scale=8, color=color, lw=lw, ls=ls,
                                 connectionstyle=f"arc3,rad={rad}"))
    if texto:
        mx, my = (a[0] + b[0]) / 2 + desp[0], (a[1] + b[1]) / 2 + desp[1]
        ax.text(mx, my, texto, fontsize=tam, color=color, ha="center", va="center", linespacing=1.15,
                bbox=dict(boxstyle="round,pad=0.12", fc="white", ec="none"))


# =============================================================== Figura 1
def topologia():
    fig, ax = lienzo(11, 6.9, (0, 110), (-2, 68))
    # productores
    ax.text(1, 65.5, "Productores (publican desde su outbox con confirmaciones)", fontsize=7, fontweight="bold", color=AZUL)
    prods = [("svc-pedidos\nPedidoCreado · Confirmado · Cancelado", 2), ("svc-rastreo\nVehiculoAsignado · NoDisponible · Liberado", 30),
             ("svc-facturacion\nFacturaEmitida · Rechazada · Anulada", 58), ("orquestador × 2 réplicas\nAsignarVehiculo · EmitirFactura · Confirmar/\nCancelarPedido · LiberarVehiculo · AnularFactura", 84)]
    for t, x in prods:
        caja(ax, x, 57.3, 25 if x < 84 else 25.5, 6.2, t, AZUL, tam=5.7)
    # exchanges principales
    caja(ax, 8, 45, 52, 5, "logiandes.eventos  (topic)  ·  clave <dominio>.<evento>.v<versión>", VINO, "#fbf3f4", tam=6.8, peso="bold")
    caja(ax, 66, 45, 40, 5, "logiandes.comandos  (direct)  ·  clave = servicio destino", VINO, "#fbf3f4", tam=6.8, peso="bold")
    for x in (14, 42, 70):
        flecha(ax, (x, 57.2), (x if x < 66 else 34, 50.3), color=AZUL)
    flecha(ax, (96, 57.2), (86, 50.3), color=AZUL)
    # colas de entrada
    colas = [
        ("orquestador.entrada", "pedidos.pedido_*.v1 (3)\nrastreo.*.v1 · facturacion.*.v1", "orquestador ×2 · 4 consumidores c/u"),
        ("rastreo.entrada", "comando «rastreo»\npedidos.pedido_confirmado.v1", "svc-rastreo · 4 consumidores"),
        ("facturacion.entrada", "comando «facturacion»", "svc-facturacion · 3 consumidores"),
        ("pedidos.entrada", "comando «pedidos»", "svc-pedidos · 2 consumidores"),
        ("notificaciones.entrada", "pedidos.pedido_creado/\nconfirmado/cancelado.v1", "svc-notificaciones · 4"),
    ]
    xs = [2, 23.6, 45.2, 66.8, 88.4]
    for (q, enl, cons), x in zip(colas, xs):
        caja(ax, x, 26.5, 19.6, 12.5, "", VERDE, "#f3f8f3")
        ax.text(x + 9.8, 37.2, q, ha="center", fontsize=6.6, fontweight="bold", color=VERDE)
        ax.text(x + 9.8, 34.4, "quórum · 3 réplicas · delivery-limit 5", ha="center", fontsize=5.4, color=GRIS)
        ax.text(x + 9.8, 31.0, enl, ha="center", va="center", fontsize=5.6, color="#202124", linespacing=1.15)
        ax.text(x + 9.8, 27.7, "→ " + cons, ha="center", fontsize=5.5, color=AZUL)
    for x in (2, 23.6, 88.4):     # suscripciones a eventos
        flecha(ax, (34 if x < 50 else 50, 44.8), (x + 9.8, 39.2), color=VINO, lw=0.9)
    for x in (23.6, 45.2, 66.8):  # comandos
        flecha(ax, (86, 44.8), (x + 9.8, 39.2), color=VINO, ls="--", lw=0.9)
    # reintentos y DLQ por dominio
    for x in xs:
        caja(ax, x + 3.6, 14.2, 16, 6.0, "<d>.reintento.5s · .30s · .2m\n(quórum, x-message-ttl)", AMBAR, "#fff8ec", tam=5.2)
        caja(ax, x, 5.2, 19.6, 5.0, "<d>.dlq  (quórum)", ROJO, "#fdf0ef", tam=6.0, peso="bold")
        flecha(ax, (x + 7.5, 26.3), (x + 7.5, 20.4), "error\ntransitorio", AMBAR, tam=4.9)
        flecha(ax, (x + 15.5, 20.4), (x + 15.5, 26.3), "TTL\nvence", AMBAR, tam=4.9)
        flecha(ax, (x + 1.4, 26.3), (x + 1.4, 10.4), "", ROJO, lw=0.9)
    ax.text(1, 1.6, "Rojo: rechazo sin reencolar (mensaje inválido o 3 reintentos agotados) o delivery-limit superado → "
            "logiandes.dlx (direct, clave <d>.entrada) → <d>.dlq, con dead-lettering «at-least-once».",
            fontsize=5.9, color=ROJO)
    ax.text(1, -0.8, "Ámbar: el consumidor publica una copia con x-intento+1 en logiandes.reintentos (clave <d>.5s|30s|2m) y confirma; "
            "al vencer el TTL vuelve por logiandes.retorno a <d>.entrada.  Alerta: Prometheus «MensajesEnDLQ» si una DLQ > 0 durante 30 s.",
            fontsize=5.9, color=AMBAR)
    fig.savefig(f"{SALIDA}/figura1-topologia.png", bbox_inches="tight", facecolor="white")


# =============================================================== Figura 2
def saga():
    fig, ax = lienzo(11, 5.4, (0, 110), (0, 54))
    E = {  # estado: (x, y, w)
        "INICIO": (1, 40, 12), "ASIGNANDO_VEHICULO": (19, 40, 20), "FACTURANDO": (47, 40, 16),
        "CONFIRMANDO": (71, 40, 17), "CONFIRMADO": (94, 40, 15),
        "COMPENSANDO_VEHICULO": (45, 14, 21), "CANCELANDO": (19, 14, 18), "CANCELADO": (1, 2.5, 14),
    }
    h = 6
    for n, (x, y, w) in E.items():
        fin = n in ("CONFIRMADO", "CANCELADO")
        color = VERDE if n == "CONFIRMADO" else (ROJO if n in ("CANCELADO", "CANCELANDO", "COMPENSANDO_VEHICULO") else AZUL)
        caja(ax, x, y, w, h, n if n != "INICIO" else "PedidoCreado\n(outbox de pedidos)", color,
             (color + "18") if fin else "white", tam=6.4, peso="bold" if fin else "normal", lw=2 if fin else 1.1)

    def c(n, lado):
        x, y, w = E[n]
        return {"d": (x + w, y + h / 2), "i": (x, y + h / 2), "a": (x + w / 2, y + h), "b": (x + w / 2, y)}[lado]

    flecha(ax, c("INICIO", "d"), c("ASIGNANDO_VEHICULO", "i"), "→ Asignar-\nVehiculo", AZUL, desp=(0, 5.2))
    flecha(ax, c("ASIGNANDO_VEHICULO", "d"), c("FACTURANDO", "i"), "VehiculoAsignado\n→ EmitirFactura", AZUL, desp=(0, 5.2))
    flecha(ax, c("FACTURANDO", "d"), c("CONFIRMANDO", "i"), "FacturaEmitida\n→ ConfirmarPedido", AZUL, desp=(0, 5.2))
    flecha(ax, c("CONFIRMANDO", "d"), c("CONFIRMADO", "i"), "Pedido-\nConfirmado", VERDE, desp=(0, 5.2))
    # compensaciones
    flecha(ax, (25, 40), (25, 20.2), "VehiculoNoDisponible\no tiempo límite (300 s)\n→ CancelarPedido", ROJO, desp=(-1, 0))
    flecha(ax, (55, 40), (55, 20.2), "FacturaRechazada\no tiempo límite (300 s)\n→ LiberarVehiculo", ROJO, desp=(0, 0))
    flecha(ax, c("COMPENSANDO_VEHICULO", "i"), c("CANCELANDO", "d"), "VehiculoLiberado\n→ CancelarPedido", ROJO, desp=(0, 5.2))
    flecha(ax, c("CANCELANDO", "b"), (8, 8.7), "PedidoCancelado", ROJO, rad=-0.25, desp=(4, -2))
    caja(ax, 70, 6, 39, 26, "", GRIS, "#fafafa")
    notas = ("Respuestas tardías (la saga ya expiró):\n"
             "  · VehiculoAsignado en CANCELANDO/CANCELADO\n      → LiberarVehiculo\n"
             "  · FacturaEmitida en COMPENSANDO/CANCELANDO/CANCELADO\n      → AnularFactura\n"
             "Eventos fuera de estado: se registran y se ignoran.\n\n"
             "Cada transición, su comando (outbox) y el message_id\n"
             "se guardan en UNA transacción de PostgreSQL.\n"
             "Tipo (Ford et al.): Parallel Saga (aeo) ·\nasíncrona · eventual · orquestada")
    ax.text(71.2, 19, notas, fontsize=6.0, va="center", color="#202124", linespacing=1.3)
    fig.savefig(f"{SALIDA}/figura2-saga.png", bbox_inches="tight", facecolor="white")


# =============================================================== Figura 3
def c4():
    fig, ax = lienzo(11, 6.6, (0, 110), (-1, 66))
    NUEVO = "#e8f0fb"
    caja(ax, 1, 54, 22, 9, "[Persona]\nCliente corporativo\n(40 empresas, 2 500 pedidos/día)", GRIS, "#f1f3f4", tam=6.4)
    caja(ax, 87, 19, 22, 8.5, "[Sistema externo]\nSRI · facturación\nelectrónica (simulado)", GRIS, "#f1f3f4", tam=6.2)
    caja(ax, 1, 19, 22, 8.5, "[Sistema externo]\nCorreo / SMS\n(simulado)", GRIS, "#f1f3f4", tam=6.2)
    zona(ax, 25, 0, 60, 64, "LogiAndes · límite del sistema (AWS us-east-1 · laboratorio Docker)", VINO)
    caja(ax, 28, 52, 24, 8.5, "[Contenedor · Python]\nAPI de pedidos (svc-pedidos)\nPOST /pedidos → pedido + outbox\nrelevo · consumidor de comandos", AZUL, NUEVO, tam=6.0)
    caja(ax, 58, 52, 24, 8.5, "[Contenedor · Python · 2 réplicas]\nOrquestador de la SAGA\nmáquina de estados persistida\nbarrido de tiempo límite", AZUL, NUEVO, tam=6.0)
    caja(ax, 28, 31, 54, 12, "", VINO, "#fbf3f4")
    ax.text(55, 40.6, "[Contenedor · RabbitMQ 4.1.8 · 3 nodos]  Bus de eventos y comandos", ha="center", fontsize=6.6, fontweight="bold", color=VINO)
    ax.text(55, 36.2, "25 colas de quórum (3 réplicas) · DLX + DLQ por dominio · reintentos 5 s / 30 s / 2 min\n"
                      "AMQPS 5671 · HTTPS 15671/15691 · distribución Erlang con mTLS · 1 usuario por servicio", ha="center",
            va="center", fontsize=5.8, color="#202124", linespacing=1.3)
    ax.text(55, 32.4, "red_mensajeria 10.0.13.0/24", ha="center", fontsize=5.6, color=GRIS)
    for i, (n, d) in enumerate([("Notificaciones", "correo al cliente"), ("Rastreo", "flota · reservas ·\nseguimiento"),
                                ("Facturación", "facturas ·\nanulaciones")]):
        caja(ax, 28 + i * 18.3, 19, 17, 8.5, f"[Contenedor · Python]\n{n}\n{d}", AZUL, NUEVO, tam=5.8)
    caja(ax, 28, 2, 26, 12.5, "[Base de datos · T3]\nPostgreSQL 16 + Patroni (3 nodos)\nvía HAProxy · TLS verify-full\nesquema y usuario por servicio:\npedidos · orquestador · rastreo ·\nfacturacion · notificaciones", VINO, "white", tam=5.6)
    caja(ax, 57, 2, 13, 12.5, "[T4]\nMinIO + KES\n+ Vault\n(documentos,\nrespaldos)", GRIS, "white", tam=5.6, ls=":")
    caja(ax, 72, 2, 11, 12.5, "[T5]\nPrometheus\nalerta\nMensajesEnDLQ", AMBAR, "#fff8ec", tam=5.6)
    flecha(ax, (23.2, 58), (27.8, 57), "HTTPS\nJSON", GRIS, desp=(0, 3))
    flecha(ax, (40, 51.8), (40, 43.2), "publica eventos\n(confirmados)", AZUL, desp=(-6, 0))
    flecha(ax, (70, 43.2), (70, 51.8), "eventos", AZUL, desp=(4, 0))
    flecha(ax, (74, 51.8), (74, 43.2), "comandos", AZUL, desp=(5, 0))
    for i in range(3):
        flecha(ax, (36.5 + i * 18.3, 30.8), (36.5 + i * 18.3, 27.7), "", AZUL)
    flecha(ax, (82.2, 23.2), (86.8, 23.2), "", GRIS)
    ax.text(84.5, 28.6, "autorización", fontsize=5.4, color=GRIS, ha="center")
    flecha(ax, (27.8, 23.2), (23.2, 23.2), "", GRIS)
    ax.text(25.5, 28.6, "envío", fontsize=5.4, color=GRIS, ha="center")
    flecha(ax, (33, 18.8), (33, 14.7), "SQL/TLS", VINO, desp=(-4, 0))
    flecha(ax, (82.6, 12), (82.2, 31.5), "", AMBAR, rad=-0.35)
    ax.text(77.5, 16.3, "scrape HTTPS", fontsize=5.4, color=AMBAR, ha="center")
    ax.text(86.5, 40, "Azul relleno = contenedores nuevos\nen la Tarea 5; punteado = sin\ncambios (T4)", fontsize=5.6, color=GRIS, va="top")
    fig.savefig(f"{SALIDA}/figura3-c4.png", bbox_inches="tight", facecolor="white")


if __name__ == "__main__":
    topologia(); saga(); c4()
    print("figuras generadas en", SALIDA)
