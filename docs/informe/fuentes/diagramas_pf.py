"""Diagrama C4 de despliegue del Proyecto Final (matplotlib).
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


def despliegue():
    fig, ax = lienzo(11, 6.6, (0, 110), (0, 66))
    ax.text(55, 64, "C4 · Despliegue de LogiAndes (laboratorio = Docker + kind en un equipo; producción = VM de la Tarea 2 con k3s)",
            ha="center", fontsize=8, fontweight="bold", color=VINO)
    zona(ax, 1, 44, 108, 17, "Red de borde / Internet  ·  NLB (prod.)  ·  NodePort 30443 (lab.)", AZUL)
    caja(ax, 4, 46, 22, 11, "Clientes corporativos\ny portal web\n(OIDC: PKCE / client credentials)", AZUL)
    caja(ax, 32, 46, 30, 11, "Borde: Nginx + ModSecurity\nOWASP CRS PL1 · límite 20 r/s por IP\nTLS 1.2/1.3 · api.logiandes.local", VINO, peso="bold")
    caja(ax, 68, 46, 18, 11, "Keycloak 26.4\nrealm logiandes\n(auth.logiandes.local)", VINO)
    caja(ax, 90, 46, 17, 11, "k6 / pruebas\n(IP exenta del\nlímite, solo lab.)", GRIS, ls=":")
    zona(ax, 1, 22, 108, 20, "Subred de aplicación 10.0.11.0/24 · nodo(s) Kubernetes (kind 1 nodo lab. · k3s 3 VM prod.) · Istio mTLS STRICT", VERDE)
    for i, (n, r) in enumerate([("pedidos", "HPA 2–5"), ("orquestador", "KEDA 2–3"), ("rastreo", "KEDA 1–3"), ("facturación", "KEDA 0–4"), ("notificaciones", "KEDA 0–4")]):
        caja(ax, 4 + i * 15.5, 26, 14, 9, f"{n}\n+ sidecar Envoy\n{r}", VERDE, tam=6.3)
    caja(ax, 82, 26, 25, 9, "Observabilidad: Prometheus,\nAdapter, Grafana, KEDA,\nmetrics-server (ns monitoreo)", AMBAR, tam=6.3)
    zona(ax, 1, 1, 34, 19, "Subred de datos 10.0.21.0/24", ROJO)
    caja(ax, 3, 3, 30, 13, "PostgreSQL 3 nodos (Patroni, etcd ×3)\nsíncrono ANY 1 · HAProxy rw/ro\npgBackRest → repo2 MinIO", ROJO, tam=6.3)
    zona(ax, 37, 1, 34, 19, "Mensajería 10.0.13.0/24", AMBAR)
    caja(ax, 39, 3, 30, 13, "RabbitMQ 4.x · 3 nodos\ncolas de quórum · TLS · DLX\nusuario por servicio", AMBAR, tam=6.3)
    zona(ax, 73, 1, 36, 19, "Almacenamiento 10.0.22.0/24 · claves 10.0.23.0/24", GRIS)
    caja(ax, 75, 3, 32, 13, "MinIO 4 nodos EC:2 · TLS · SSE-KMS\nKES → Vault (Shamir 3/5)\npg-backups · documentos · evidencias", GRIS, tam=6.3)
    flecha(ax, (26, 51.5), (32, 51.5), "HTTPS")
    flecha(ax, (62, 51.5), (68, 51.5), "")
    flecha(ax, (47, 46), (11, 35), "mTLS + JWT", VERDE, desp=(-6, 2))
    flecha(ax, (18, 26), (18, 16), "TLS 5432", ROJO, desp=(5, 0))
    flecha(ax, (40, 26), (54, 16), "AMQPS 5671", AMBAR, desp=(4, 0))
    flecha(ax, (24, 9.5), (75, 9.5), "S3 HTTPS (respaldos)", GRIS, rad=-0.18, desp=(0, -7))
    fig.savefig(f"{SALIDA}/pf-c4-despliegue.png", bbox_inches="tight"); plt.close(fig)


if __name__ == "__main__":
    despliegue()
