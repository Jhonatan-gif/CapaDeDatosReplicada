"""Figura 4 del informe de la Tarea 5: mensajes listos en cada cola <d>.entrada durante
las tres corridas del Paso 5.
Uso: python3 grafico_colas_t5.py <corrida1.csv> <corrida2.csv> <corrida3.csv> <salida.png>
"""
import csv
import sys
from collections import defaultdict

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

# Paleta categórica validada (slots 1-5 en orden fijo; color = entidad, no rango)
COLORES = {"orquestador": "#257de0", "rastreo": "#f47230", "facturacion": "#00b894",
           "pedidos": "#f2a600", "notificaciones": "#ee7fac"}
TINTA, TENUE = "#202124", "#5f6368"


def leer(ruta):
    series = defaultdict(list)
    with open(ruta, encoding="utf-8") as f:
        for fila in csv.DictReader(f):
            if fila["cola"].endswith(".entrada"):
                series[fila["cola"].split(".")[0]].append((int(fila["t_s"]), int(fila["listos"])))
    return series


def panel(ax, series, titulo):
    ax.axvspan(60, 135, color="#e0e0e0", alpha=0.55, lw=0)
    ax.axvspan(180, 245, color="#d6d6d6", alpha=0.55, lw=0)
    ax.axvline(300, color=TENUE, lw=0.8, ls="--")
    for nombre, color in COLORES.items():
        pts = sorted(series.get(nombre, []))
        if pts:
            ax.plot([p[0] for p in pts], [p[1] for p in pts], color=color, lw=2, label=nombre)
    ax.set_title(titulo, fontsize=8.2, color=TINTA, loc="left")
    ax.grid(axis="y", color="#e8e8e8", lw=0.6)
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    for s in ("left", "bottom"):
        ax.spines[s].set_color("#bdbdbd")
    ax.tick_params(labelsize=7, colors=TENUE)
    ax.set_xlabel("segundos desde el inicio de la carga", fontsize=7.5, color=TENUE)
    ax.set_ylim(-300, 10800)
    ax.text(97, 10650, "(a)", fontsize=7, ha="center", va="top", color=TINTA)
    ax.text(212, 10650, "(b)", fontsize=7, ha="center", va="top", color=TINTA)
    ax.text(310, 10650, "fin de la carga", fontsize=6.5, ha="left", va="top", color=TENUE)


def main():
    titulos = ["Corrida 1 · 2 consumidores en rastreo",
               "Corrida 2 · rastreo con SKIP LOCKED y 4 consumidores",
               "Corrida 3 · además 3 relevos en rastreo y facturación"]
    fig, ejes = plt.subplots(1, 3, figsize=(12, 3.5), dpi=200, sharey=True)
    for ax, ruta, titulo in zip(ejes, sys.argv[1:4], titulos):
        panel(ax, leer(ruta), titulo)
        ax.set_xlim(0, 1000)
    ejes[0].set_ylabel("mensajes listos en la cola", fontsize=7.5, color=TENUE)
    ejes[0].legend(fontsize=7, frameon=False, loc="upper right", bbox_to_anchor=(1.0, 0.82))
    fig.tight_layout()
    fig.savefig(sys.argv[4], bbox_inches="tight", facecolor="white")


if __name__ == "__main__":
    main()
