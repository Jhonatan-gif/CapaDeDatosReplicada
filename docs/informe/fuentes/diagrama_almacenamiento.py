"""Figura 1 del informe de la Tarea 4: clúster de almacenamiento, gestión de claves y redes.
Uso (en un contenedor con matplotlib):  python3 diagrama_almacenamiento.py salida.png
"""
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch

VINO, GRIS, AZUL, VERDE, AMBAR = "#7B2432", "#5f6368", "#1a5fa8", "#2e7d32", "#b26a00"
fig, ax = plt.subplots(figsize=(11, 6.6), dpi=200)
ax.set_xlim(0, 110); ax.set_ylim(-3, 66); ax.axis("off")


def caja(x, y, w, h, texto, borde=GRIS, fondo="white", tam=7.2, peso="normal", estilo="round,pad=0.25,rounding_size=0.8", ls="-", alin="center"):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle=estilo, ec=borde, fc=fondo, lw=1.1, ls=ls))
    if texto:
        tx = x + w / 2 if alin == "center" else x + 0.8
        ax.text(tx, y + h / 2, texto, ha=alin, va="center", fontsize=tam, fontweight=peso, color="#202124", linespacing=1.25)


def red(x, y, w, h, nombre, color):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.2,rounding_size=1.2", ec=color, fc=color + "0f", lw=1.3, ls="--"))
    ax.text(x + 0.8, y + h - 1.4, nombre, fontsize=7.4, fontweight="bold", color=color, va="center")


def flecha(a, b, texto="", color=GRIS, rad=0.0, tam=6.3, desp=(0, 0), ambos=False):
    ax.add_patch(FancyArrowPatch(a, b, arrowstyle="<|-|>" if ambos else "-|>", mutation_scale=9, color=color, lw=1.1,
                                 connectionstyle=f"arc3,rad={rad}"))
    if texto:
        mx, my = (a[0] + b[0]) / 2 + desp[0], (a[1] + b[1]) / 2 + desp[1]
        ax.text(mx, my, texto, fontsize=tam, color=color, ha="center", va="center",
                bbox=dict(boxstyle="round,pad=0.15", fc="white", ec="none"))


# ---------------- redes de clientes (Tarea 2/3)
red(1, 44, 27, 20, "red_app 10.0.11.0/24", AZUL)
caja(2.5, 56.5, 24, 4.2, "Servicio de documentos (T5)\nsvc-documentos · RW documentos", AZUL)
caja(2.5, 51.3, 24, 4.2, "App del repartidor (T5)\nsvc-evidencias · RW evidencias", AZUL)
caja(2.5, 46.1, 24, 4.2, "Auditoría · cuenta auditoria\nsolo lectura (3 buckets)", AZUL)

red(1, 20, 27, 22, "red_datos 10.0.21.0/24", VINO)
caja(2.5, 32.5, 24, 6.2, "pg1 · pg2 · pg3 (Patroni)\npgBackRest repo2 · svc-pgbackrest\nGet/Put/List · sin borrado", VINO)
caja(2.5, 26.4, 24, 4.8, "pg-expira (tarea programada)\nsvc-pgbackrest-expira · expire", VINO)
caja(2.5, 21.3, 24, 3.9, "repo1: MinIO 1 nodo (T3, transición)", GRIS, ls=":")

red(1, 9, 27, 9.5, "red_restauracion 10.0.29.0/24", GRIS)
caja(2.5, 10.3, 24, 4.6, "pg-restore · restauración de prueba\ndesde repo2 (aislada)", GRIS)

# ---------------- almacenamiento
red(33, 20, 46, 44, "red_almacen 10.0.22.0/24 (interna)", VERDE)
ax.text(56, 59.6, "MinIO distribuido · 4 nodos × 1 unidad · EC:2 · TLS 1.3", fontsize=7.0, fontweight="bold", ha="center", color=VERDE)
ax.text(56, 57.3, "s3.logiandes.local → .41-.44 en cada red de clientes", fontsize=6.4, ha="center", color=GRIS)
for i in range(4):
    x = 35.5 + i * 10.8
    caja(x, 45, 9.4, 10, f"minio{i+1}\n10.0.22.1{i+1}\n\nunidad\n/data", VERDE, tam=6.6)
ax.text(56, 43, "Tolera 2 unidades caídas para lectura y 1 para escritura (quórum 3)", fontsize=6.2, ha="center", color=VERDE)
caja(35, 28.5, 42, 12.3, "", VERDE, fondo="#f3f8f3")
ax.text(36, 39.2, "Buckets: versionado · SSE-KMS por defecto · cuota · ILM", fontsize=6.6, fontweight="bold", color=VERDE)
filas = [("pg-backups", "clave-respaldos", "100 GiB", "7 d (no act.)"),
         ("documentos", "clave-documentos-2", "250 GiB", "90 d (no act.)"),
         ("evidencias", "clave-evidencias", "600 GiB", "730 d / 30 d")]
for k, f in enumerate(filas):
    yy = 36.5 - k * 2.6
    for j, (t, xx) in enumerate(zip(f, (36, 46, 61.5, 67.5))):
        ax.text(xx, yy, t, fontsize=6.4, family="monospace" if j < 2 else None, color="#202124")
caja(35, 21.5, 42, 5.2, "Una cuenta por servicio (storage/minio/politicas/*.json)\nninguna puede borrar versiones: deny DeleteObjectVersion", GRIS, tam=6.1)

# ---------------- claves
caja(84, 45, 24, 10.5, "KES 2025-03-12\n10.0.22.20 · 10.0.23.20\nmTLS: solo cert. de MinIO\ny del operador\npolítica minio: sin borrar claves", AMBAR, tam=6.6, peso="bold")
red(82, 20, 27.5, 21.5, "red_claves 10.0.23.0/24 (interna)", AMBAR)
caja(84, 25.5, 23.5, 11.2, "Vault 1.18 · 10.0.23.30\nRaft persistente · TLS\nsellado Shamir 3 de 5\nKV kv/logiandes (claves KMS)\nTransit kes-envoltura\nauditoría a archivo", AMBAR, tam=6.6, peso="bold")
caja(84, 21, 23.5, 3.4, "Instantáneas Raft → us-east-2 + Ecuador", AMBAR, tam=6.1, ls=":")
caja(84, 58.2, 24, 5.6, "5 custodios en Ecuador\n(3 fragmentos para desellar)", GRIS, tam=6.6, ls=":")

# ---------------- flechas
flecha((26.5, 53.4), (34.6, 51), "", AZUL)
flecha((26.5, 35.6), (34.6, 48.5), "", VINO)
flecha((26.5, 28.8), (34.6, 47.5), "", VINO)
flecha((26.5, 12.6), (34.6, 46.5), "", GRIS)
flecha((78.8, 50), (83.8, 50), "mTLS", AMBAR)
flecha((96, 44.8), (96, 37), "TLS · AppRole", AMBAR, desp=(-6, 2.2))
flecha((96, 58), (96, 55.7), "", GRIS)

# ---------------- jerarquía de claves
caja(1, 0.5, 108, 6.8, "", GRIS, fondo="#fbf7f2")
ax.text(2, 5.6, "Cifrado en sobre (envelope)  ·  todas las flechas hacia MinIO son HTTPS S3 a s3.logiandes.local (TLS 1.3, CA propia)", fontsize=6.8, fontweight="bold", color=VINO)
cadena = "fragmentos Shamir → clave raíz de Vault → barrera → Transit kes-envoltura → clave KMS por bucket (KES) → DEK única por objeto (en xl.meta) → objeto"
ax.text(2, 2.6, cadena, fontsize=6.4, color="#202124")
ax.text(1, -2, "Fuente: elaboración propia.", fontsize=6.4, color=GRIS, style="italic")

plt.savefig(sys.argv[1] if len(sys.argv) > 1 else "figura1.png", bbox_inches="tight", facecolor="white")
