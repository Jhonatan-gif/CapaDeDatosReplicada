"""Figura del informe de la Tarea 6 (matplotlib).
Uso: python3 diagramas_t6.py <directorio-salida>
  figura1-arquitectura-seguridad.png   borde (WAF + limitación), identidad (Keycloak) y malla (Istio mTLS STRICT)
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
def arquitectura():
    fig, ax = lienzo(11, 7.0, (0, 110), (1, 70))
    MALLA = "#e8f0fb"
    caja(ax, 1, 57, 17, 8, "[Persona]\nPortal web\n(código + PKCE)", GRIS, "#f1f3f4", tam=6.2)
    caja(ax, 1, 47.5, 17, 8, "[Sistema externo]\nIntegración Farmasur\n(credenciales de cliente)", GRIS, "#f1f3f4", tam=6.0)
    caja(ax, 1, 37.5, 17, 7.5, "[Prueba]\nPod sin malla\n(ns pruebas, sin sidecar)", ROJO, "#fdeceb", tam=6.0, ls="--")
    zona(ax, 21, 17, 88, 52, "Clúster Kubernetes kind «logiandes» · Istio 1.32 (istiod) · NodePort 30443", VINO)
    zona(ax, 24, 45, 26, 21, "ns borde (en la malla)", AZUL)
    caja(ax, 26, 46.5, 22, 16.5, "Nginx 1.30 + ModSecurity 3.0.19\nOWASP CRS 4.32 · PL1 bloqueo (PL2 detección)\nexclusiones 100100–100120\nlimit_req 20 r/s + ráfaga 40 por IP → 429\nTLS 1.2/1.3 · api. y auth.logiandes.local\npre-filtro «Bearer» → 401\n+ sidecar Envoy (salida mTLS)", AZUL, "white", tam=5.0)
    zona(ax, 24, 19, 26, 20.5, "ns identidad (fuera de la malla)", AMBAR)
    caja(ax, 26, 20.3, 22, 15.5, "Keycloak 26.4 · realm logiandes\nHTTPS 8443 · RS256 · token 5 min\nportal-logiandes (público, PKCE S256)\nintegracion-farmasur / -auditoria\n(confidenciales, client_credentials)\nroles: cliente-corporativo, despachador,\nauditor · aud = api-logiandes", AMBAR, "#fff8ec", tam=5.3)
    zona(ax, 54, 19, 53, 47, "ns logiandes · PeerAuthentication STRICT · deny-all + ALLOW por identidad", AZUL)
    caja(ax, 57, 48, 22, 12, "svc-pedidos\nRequestAuthentication (JWKS,\niss, aud, exp) + AuthorizationPolicy\nde roles por método", AZUL, MALLA, tam=5.6)
    caja(ax, 84, 54, 20, 7, "svc-facturacion\nGET /facturas/*", AZUL, MALLA, tam=5.8)
    caja(ax, 84, 43, 20, 7, "svc-rastreo\nGET /seguimiento/*", AZUL, MALLA, tam=5.8)
    caja(ax, 57, 22, 22, 7, "svc-notificaciones", AZUL, MALLA, tam=5.8)
    caja(ax, 84, 22, 20, 7, "orquestador × 2", AZUL, MALLA, tam=5.8)
    caja(ax, 21, 3, 88, 9.5, "Fuera de Kubernetes (ServiceEntry, outboundTrafficPolicy REGISTRY_ONLY)\nRabbitMQ 3 nodos · AMQPS 5671 (Tarea 5)  ·  PostgreSQL/Patroni vía HAProxy 5432 TLS (Tarea 3; Keycloak usa su propia base «keycloak»)", GRIS, "white", tam=5.8, ls=":")
    flecha(ax, (18.2, 61), (25.8, 58), "HTTPS", GRIS, desp=(0, 2.4))
    flecha(ax, (18.2, 51.5), (25.8, 51.5), "HTTPS", GRIS, desp=(0, 2.2))
    flecha(ax, (37, 46.3), (37, 36.1), "/realms · HTTPS verificado", AMBAR, desp=(7.5, -0.5), tam=5.2)
    flecha(ax, (48.2, 54), (56.8, 54), "mTLS\nsa/gateway", VERDE, desp=(0, 3.6), lw=1.4)
    flecha(ax, (79.2, 56.5), (83.8, 57.5), "", VERDE, lw=1.4)
    flecha(ax, (79.2, 51), (83.8, 47.5), "", VERDE, lw=1.4)
    ax.text(81.5, 52.3, "mTLS\nsvc-pedidos", fontsize=5.0, color=VERDE, ha="center", va="center")
    flecha(ax, (70, 29.3), (90, 53.8), "", ROJO, ls="--", rad=-0.22)
    ax.text(83.5, 36.5, "403 RBAC\nnotificaciones → facturación", fontsize=5.2, color=ROJO, ha="center", va="center",
            bbox=dict(boxstyle="round,pad=0.12", fc="white", ec="none"))
    flecha(ax, (18.2, 43.8), (55.5, 43.8), "", ROJO, ls="--")
    ax.text(55.8, 43.8, "✕", fontsize=9, color=ROJO, ha="left", va="center", fontweight="bold")
    ax.text(36.5, 42.3, "texto plano a facturacion:8080 → rechazado (filter_chain_not_found)", fontsize=5.0, color=ROJO, ha="center")
    flecha(ax, (60, 47.8), (48.3, 32), "JWKS", AMBAR, ls=":", desp=(3, -3))
    flecha(ax, (80.5, 21.8), (80.5, 12.8), "AMQPS · SQL/TLS", GRIS, desp=(7, 0))
    flecha(ax, (37, 20.1), (37, 12.8), "SQL/TLS", GRIS, desp=(4.5, 0))
    ax.text(1, 1.2, "Verde = mTLS permitido por política · rojo discontinuo = intentos que la plataforma rechaza", fontsize=5.6, color=GRIS)
    fig.savefig(f"{SALIDA}/figura1-arquitectura-seguridad.png", bbox_inches="tight", facecolor="white")


if __name__ == "__main__":
    arquitectura()
    print("figura generada en", SALIDA)
