"""Figura 1 del informe de la Tarea 7 (matplotlib).
Uso: python3 diagramas_t7.py <directorio-salida>
  t7-figura1-escalado.png   HPA, Prometheus Adapter, KEDA y Prometheus sobre los servicios de la T6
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


def arquitectura():
    fig, ax = lienzo(11, 6.4, (0, 110), (0, 64))
    MALLA = "#e8f0fb"
    # carga
    caja(ax, 0.5, 40, 15, 9, "k6 · 172.19.0.250\nrampa · pico · sostenida\n(exenta del límite por IP)", AZUL, tam=5.8)
    # borde
    caja(ax, 19, 40, 14, 9, "Borde Nginx\nTLS · WAF CRS · JWT\n(Tarea 6)", VINO, tam=6.5)
    flecha(ax, (16.1, 44.5), (18.4, 44.5), "", AZUL)
    # malla
    zona(ax, 37, 3, 71, 58, "Clúster kind «logiandes» · namespace logiandes (malla Istio, mTLS STRICT) · 1 nodo, 8 vCPU", AZUL)
    caja(ax, 40.5, 38, 18, 12, "pedidos (API)\nHPA 2–5\nCPU app 60 %\n10 sol/s por Pod", AZUL, fondo=MALLA, tam=6.4, peso="bold")
    flecha(ax, (33.6, 44.5), (40.4, 44.5), "", VINO)
    caja(ax, 63, 50, 16, 7, "orquestador (SAGA)\nKEDA 2–3", AZUL, fondo=MALLA, tam=6.3)
    caja(ax, 63, 33, 16, 12, "RabbitMQ (T5)\ncolas de quórum\n*.entrada", AMBAR, tam=6.5)
    flecha(ax, (58.6, 46), (62.4, 42), "eventos\n(outbox)", AMBAR, tam=5.6, desp=(-1.2, 1.5))
    flecha(ax, (71, 45.6), (71, 49.4), "", AMBAR)
    flecha(ax, (73, 49.4), (73, 45.6), "", AMBAR)
    for i, (n, r, j) in enumerate([("rastreo", "KEDA 1–3", ""), ("facturación", "KEDA 0–4", "escala a cero"), ("notificaciones", "KEDA 0–4", "escala a cero")]):
        y = 41 - i * 10
        caja(ax, 86, y, 18, 7, f"{n}\n{r}" + (f" · {j}" if j else ""), AZUL, fondo=MALLA, tam=6.2)
        flecha(ax, (79.6, 39), (85.4, y + 3.5), "", AMBAR)
    # control
    caja(ax, 41, 7, 17, 11, "Prometheus 3.17\nscrape 10 s (app :9464,\nRabbitMQ :15691, kube-state)", GRIS, tam=6.0)
    caja(ax, 41, 22, 17, 8, "Prometheus Adapter\nhttp_requests_per_second\n(custom.metrics)", VERDE, tam=6.0)
    caja(ax, 63, 7, 16, 11, "KEDA 2.21\nrabbitmq · QueueLength 20\nTriggerAuthentication → Secret", VERDE, tam=6.0)
    caja(ax, 86, 7, 18, 8, "metrics-server\n(kubectl top) · Grafana", GRIS, tam=6.0)
    flecha(ax, (49.5, 18.6), (49.5, 21.4), "", VERDE)
    flecha(ax, (49.5, 30.6), (49.5, 37.4), "HPA", VERDE, tam=6.0, desp=(2.5, 0))
    flecha(ax, (71, 18.6), (71, 32.4), "longitud de cola\n(API de gestión, TLS,\nusuario svc-keda)", VERDE, tam=5.4, desp=(-6.5, 0))
    flecha(ax, (79.6, 13), (85.4, 30.5), "réplicas", VERDE, tam=5.6, rad=-0.2, desp=(1, -3))
    # fuera del clúster
    caja(ax, 1, 8, 30, 14, "Fuera del clúster, en la misma VM\nPostgreSQL/Patroni (T3) · HAProxy\nmax_connections 100 → límite de réplicas\nKeycloak (T6)", GRIS, tam=6.0)
    flecha(ax, (40.4, 40), (31.6, 18), "pool PG_POOL_MAX\npor réplica", GRIS, tam=5.4, rad=0.15, desp=(-3, 2))
    fig.savefig(f"{SALIDA}/t7-figura1-escalado.png", bbox_inches="tight", facecolor="white")


arquitectura()
