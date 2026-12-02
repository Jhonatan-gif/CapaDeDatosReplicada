#!/usr/bin/env python3
"""Genera las figuras del informe de la Tarea 3 en evidencias/figuras/.

  fig_arquitectura.png  capa de datos desplegada y su relación con la red de la Tarea 2
  fig_comparacion.png   RPO vs. latencia p95 en los 4 escenarios de failover
  fig_pitr.png          desglose del tiempo de restauración PITR
"""
import glob
import json
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch

EV = os.environ.get("EVIDENCIAS", "/trabajo/evidencias")
OUT = os.path.join(EV, "figuras")
os.makedirs(OUT, exist_ok=True)

AZUL, ROJO, VERDE, OCRE, GRIS = "#3d6b85", "#7b2432", "#3f7d4e", "#b8862b", "#555555"


def ultimo(patron):
    a = sorted(glob.glob(os.path.join(EV, patron, "resultados.json")))
    return json.load(open(a[-1])) if a else None


# ------------------------------------------------------------------ arquitectura
def caja(ax, x, y, w, h, texto, borde, fondo="#ffffff", negrita=False, fs=8.5):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.02,rounding_size=0.12",
                                ec=borde, fc=fondo, lw=1.6))
    ax.text(x + w / 2, y + h / 2, texto, ha="center", va="center", fontsize=fs,
            fontweight="bold" if negrita else "normal", color="#222")


def flecha(ax, x1, y1, x2, y2, color=GRIS, texto=None, estilo="-|>", ls="-", tx=0, ty=0.12):
    ax.annotate("", xy=(x2, y2), xytext=(x1, y1),
                arrowprops=dict(arrowstyle=estilo, color=color, lw=1.4, ls=ls))
    if texto:
        ax.text((x1 + x2) / 2 + tx, (y1 + y2) / 2 + ty, texto, fontsize=7, color=color, ha="center")


fig, ax = plt.subplots(figsize=(11, 6.2))
ax.set_xlim(0, 22); ax.set_ylim(0, 12.4); ax.axis("off")

# Subredes
ax.add_patch(FancyBboxPatch((0.3, 8.9), 5.2, 3.1, boxstyle="round,pad=0.05", ec=AZUL, fc="#eef4f8", lw=1.4, ls="--"))
ax.text(0.5, 11.65, "Subred de aplicación 10.0.11.0/24", fontsize=9, color=AZUL, fontweight="bold")
ax.add_patch(FancyBboxPatch((6.2, 0.4), 15.4, 11.6, boxstyle="round,pad=0.05", ec=OCRE, fc="#fbf7ee", lw=1.4, ls="--"))
ax.text(6.4, 11.65, "Subred de datos 10.0.21.0/24 (Tarea 2) · sin salida a Internet", fontsize=9, color=OCRE, fontweight="bold")
ax.add_patch(FancyBboxPatch((0.3, 0.4), 5.2, 3.6, boxstyle="round,pad=0.05", ec=GRIS, fc="#f2f2f2", lw=1.4, ls="--"))
ax.text(0.5, 3.65, "Red aislada de restauración 10.0.29.0/24", fontsize=8.5, color=GRIS, fontweight="bold")

caja(ax, 0.9, 9.3, 4.0, 1.7, "Cliente / API Core\n(generador de carga)\n10.0.11.20", AZUL, "#e6eff5")
caja(ax, 6.8, 8.9, 4.6, 2.2, "HAProxy  10.0.21.10\nrw :5432 → GET /primary\nro :5433 → GET /replica", ROJO, "#f6e9eb")
caja(ax, 13.0, 9.6, 7.8, 1.6, "etcd ×3  (10.0.21.11-13)\nconsenso y bloqueo de líder (ttl 30 s)", GRIS, "#efefef")
caja(ax, 6.8, 4.9, 4.3, 2.2, "pg3 · PRIMARIO\nPostgreSQL 16 + Patroni\n10.0.21.23", ROJO, "#f6e9eb", True)
caja(ax, 12.3, 4.9, 3.9, 2.2, "pg1 · réplica\n(quórum ANY 1)\n10.0.21.21", AZUL, "#e6eff5", True)
caja(ax, 16.9, 4.9, 3.9, 2.2, "pg2 · réplica\n(quórum ANY 1)\n10.0.21.22", AZUL, "#e6eff5", True)
caja(ax, 12.3, 0.9, 8.5, 2.2, "MinIO (S3, TLS) 10.0.21.30 · bucket logiandes-pgbackrest\nrepositorio pgBackRest cifrado AES-256 · WAL continuo\ncompleto semanal + diferencial diario · retención 2F/7D", OCRE, "#f8efdc")
caja(ax, 0.9, 0.9, 4.0, 2.2, "pg-restore\nrestauración PITR\n10.0.29.40", GRIS, "#ffffff")

flecha(ax, 4.9, 10.15, 6.8, 10.15, AZUL, "TLS 1.3 + SCRAM", ty=0.5)
flecha(ax, 9.1, 8.9, 9.0, 7.1, ROJO, "rw", tx=0.35, ty=0)
flecha(ax, 11.4, 9.2, 13.8, 7.1, AZUL, "ro", ls="--", tx=0.3, ty=0)
flecha(ax, 11.1, 6.0, 12.3, 6.0, ROJO, "streaming TLS", ty=0.18)
flecha(ax, 11.1, 5.4, 16.9, 5.4, ROJO, "", ls="-")
for x in (9.0, 14.2, 18.8):
    flecha(ax, x, 7.1, x if x != 9.0 else 13.4, 9.6, GRIS, estilo="<|-|>")
flecha(ax, 8.9, 4.9, 12.3, 2.3, OCRE, "archive-push async\n+ respaldos", tx=-0.9, ty=-0.2)
flecha(ax, 12.3, 1.6, 4.9, 1.9, GRIS, "restore --type=time", ls="--", ty=0.15)
ax.text(11.0, 0.05, "Solo HAProxy está en ambas subredes; PostgreSQL acepta solo hostssl + scram-sha-256 (pg_hba) y rechaza lo demás.",
        fontsize=7.5, color="#333", ha="center")
fig.tight_layout()
fig.savefig(os.path.join(OUT, "fig_arquitectura.png"), dpi=180)
plt.close(fig)

# ------------------------------------------------------------------ comparación
esc = [("Asíncrono\nLAN", "failover-async-*", AZUL),
       ("Síncrono\nLAN", "failover-sync-*", VERDE),
       ("Asíncrono\n100 ms", "wan100ms-failover-async-*", AZUL),
       ("Síncrono\n100 ms", "wan100ms-failover-sync-*", VERDE)]
datos = [(n, ultimo(p), c) for n, p, c in esc]
datos = [d for d in datos if d[1]]

fig, axs = plt.subplots(1, 3, figsize=(11, 3.6))
nombres = [d[0] for d in datos]
colores = [d[2] for d in datos]
for ax, clave, titulo, unidad, obj in [
        (axs[0], "rto_s", "RTO de conmutación", "s", 60),
        (axs[1], "rpo_escrituras_perdidas", "Escrituras confirmadas perdidas", "escrituras", None),
        (axs[2], "p95_ms_antes", "Latencia p95 de escritura", "ms", 400)]:
    vals = [d[1][clave] for d in datos]
    b = ax.bar(range(len(vals)), vals, color=colores, alpha=.85)
    for r, v in zip(b, vals):
        ax.text(r.get_x() + r.get_width() / 2, r.get_height(), f"{round(v, 1):g}", ha="center", va="bottom", fontsize=8)
    if obj:
        ax.axhline(obj, color=ROJO, ls=":", lw=1.3)
        ax.text(len(vals) - 0.5, obj, f"objetivo {obj} {unidad}", color=ROJO, fontsize=7, ha="right", va="bottom")
    ax.set_xticks(range(len(vals)), nombres, fontsize=8)
    ax.set_xlabel("LAN = misma subred · 100 ms = réplicas emuladas en otra AZ/región", fontsize=6.5)
    ax.set_title(titulo, fontsize=9.5)
    ax.set_ylabel(unidad, fontsize=8)
    ax.grid(axis="y", alpha=.3)
    ax.spines[["top", "right"]].set_visible(False)
axs[0].set_ylim(0, 70)
axs[1].set_ylim(0, 7)
axs[2].set_ylim(0, 450)
fig.tight_layout()
fig.savefig(os.path.join(OUT, "fig_comparacion.png"), dpi=180)
plt.close(fig)

# ------------------------------------------------------------------ PITR
pitr = [json.load(open(f)) for f in sorted(glob.glob(os.path.join(EV, "pitr-*", "resultados.json")))]
if pitr:
    fig, ax = plt.subplots(figsize=(8, 2.6))
    etiquetas = [f"{p['filas_cargadas']:,} pedidos".replace(",", " ") for p in pitr]
    a = [p["rto_fase_restore_s"] for p in pitr]
    b = [p["rto_fase_replay_y_promocion_s"] for p in pitr]
    ax.barh(etiquetas, a, color=OCRE, label="pgbackrest restore (copia y descifrado)")
    ax.barh(etiquetas, b, left=a, color=AZUL, label="reproducción del WAL + promoción")
    for i, p in enumerate(pitr):
        ax.text(a[i] + b[i] + 0.2, i, f"{p['rto_restauracion_s']} s · datos coinciden: "
                f"{'sí' if p['datos_coinciden'] else 'NO'}", va="center", fontsize=8)
    ax.set_xlabel("segundos")
    ax.set_xlim(0, max(x + y for x, y in zip(a, b)) * 1.7)
    ax.legend(fontsize=7.5, loc="upper right")
    ax.spines[["top", "right"]].set_visible(False)
    ax.set_title("Tiempo de restauración PITR (objetivo ≤ 4 h)", fontsize=9.5)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "fig_pitr.png"), dpi=180)
    plt.close(fig)

print("figuras en", OUT, os.listdir(OUT))
