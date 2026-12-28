"""Gráficas de la Tarea 7 a partir de los datos exportados de Prometheus (paso 10 s).
uso: python graficas_t7.py <dir_salida> <resultado1> [<resultado2> ...]
     python graficas_t7.py --comparar <dir_salida> <carpeta1> <etiqueta1> [<carpeta2> <etiqueta2> ...]
Cada <resultado> es una carpeta load/resultados/<perfil>-<fecha>/ con prometheus.json e inicio.epoch.
Eje x: minutos desde el inicio de k6. Colores fijos por servicio (no por rango)."""
import json
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

COLOR = {"pedidos": "#257de0", "rastreo": "#f47230", "facturacion": "#00b894", "notificaciones": "#f2a600",
         "orquestador": "#6a4ce2"}
TEXTO, SEC, REJILLA = "#202124", "#5f6368", "#e6e6e6"
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 7, "axes.edgecolor": "#bdbdbd", "axes.labelcolor": SEC,
                     "xtick.color": SEC, "ytick.color": SEC, "axes.titlesize": 7.6, "axes.titleweight": "bold",
                     "axes.titlecolor": TEXTO, "axes.titlelocation": "left", "legend.fontsize": 6.2, "legend.frameon": False,
                     "axes.spines.top": False, "axes.spines.right": False, "lines.linewidth": 1.4})


def cargar(d):
    j = json.load(open(os.path.join(d, "prometheus.json")))
    t0 = int(open(os.path.join(d, "inicio.epoch")).read())
    fin = int(open(os.path.join(d, "fin.epoch")).read())
    return j, t0, fin


def serie(j, nombre, t0, filtro=lambda e: True):
    out = []
    for s in j["series"].get(nombre, []):
        if filtro(s["etiquetas"]):
            out.append((s["etiquetas"], [(t - t0) / 60 for t, v in s["valores"] if v is not None],
                        [v for t, v in s["valores"] if v is not None]))
    return out


def max_por_tiempo(series):
    """kube-state-metrics puede exponer la misma serie dos veces (p. ej. tras reiniciarse): se toma el máximo."""
    acc = {}
    for _, xs, ys in series:
        for x, y in zip(xs, ys):
            acc[round(x, 4)] = max(acc.get(round(x, 4), 0), y)
    k = sorted(acc)
    return k, [acc[x] for x in k]


def suma_por_tiempo(series):
    acc = {}
    for _, xs, ys in series:
        for x, y in zip(xs, ys):
            acc[round(x, 4)] = acc.get(round(x, 4), 0) + y
    k = sorted(acc)
    return k, [acc[x] for x in k]


def app(pod):
    import re
    return re.sub(r"-[a-z0-9]+-[a-z0-9]+$", "", pod or "")


def rejilla(ax):
    ax.grid(axis="y", color=REJILLA, lw=0.6)
    ax.set_axisbelow(True)


def marcar(ax, fin_min, eventos):
    ax.axvline(fin_min, color="#9e9e9e", lw=0.8, ls=":")
    for (a, b, txt) in eventos:
        ax.axvspan(a, b, color="#9e9e9e", alpha=0.10, lw=0)


def figura_perfil(d, salida, titulo, eventos=()):
    j, t0, fin = cargar(d)
    fm = (fin - t0) / 60
    fig, axs = plt.subplots(3, 2, figsize=(7.2, 6.4), sharex=True)
    (a1, a2), (a3, a4), (a5, a6) = axs
    # 1 réplicas listas
    for dep in ("pedidos", "rastreo", "facturacion", "notificaciones", "orquestador"):
        x, y = max_por_tiempo(serie(j, "replicas_listas", t0, lambda e, d=dep: e.get("deployment") == d))
        if x:
            a1.step(x, y, where="post", color=COLOR[dep], label=dep)
    a1.set_title("Réplicas listas por servicio"); a1.set_ylabel("réplicas")
    a1.legend(ncol=3, loc="upper left"); a1.set_ylim(bottom=0)
    # 2 carga ofrecida y servida
    for e, xs, ys in serie(j, "k6_solicitudes_por_s", t0):
        a2.plot(xs, ys, color=COLOR["pedidos"], label="enviadas por k6 (API)")
    a2.set_title("Solicitudes por segundo"); a2.set_ylabel("sol/s"); a2.set_ylim(bottom=0)
    # 3 p95
    for e, xs, ys in serie(j, "k6_p95_s", t0, lambda e: e.get("name") == "POST /api/pedidos"):
        a3.plot(xs, [y * 1000 for y in ys], color=COLOR["pedidos"], label="p95 POST acumulado desde el inicio (cliente k6)")
    for e, xs, ys in serie(j, "p95_servidor_post_s", t0):
        a3.plot(xs, [y * 1000 for y in ys], color=COLOR["orquestador"], lw=1.0, label="p95 POST en ventana de 1 min (servidor; histograma hasta 5 s)")
    a3.axhline(400, color=SEC, lw=0.9, ls="--"); a3.text(1.0, 0.0, "SLO 400 ms ", color=SEC, fontsize=6, transform=a3.get_yaxis_transform(), ha="right", va="bottom")
    a3.set_title("Latencia p95"); a3.set_ylabel("ms"); a3.set_ylim(bottom=0, top=a3.get_ylim()[1] * 1.25); a3.legend(loc="upper left", fontsize=5.6)
    # 4 errores
    tot = suma_por_tiempo(serie(j, "k6_solicitudes_por_s", t0))
    err = dict(zip(*suma_por_tiempo(serie(j, "k6_errores_por_s", t0))))
    xs = [x for x, y in zip(*tot) if y > 0]
    ys = [100 * err.get(x, 0) / y for x, y in zip(*tot) if y > 0]
    a4.plot(xs, ys, color="#ec4647", label="% respuestas con error")
    a4.axhline(0.1, color=SEC, lw=0.9, ls="--"); a4.text(0.2, 0.1, " SLO 0,1 %", color=SEC, fontsize=6, va="bottom")
    a4.set_title("Tasa de error (cliente k6)"); a4.set_ylabel("%"); a4.set_ylim(bottom=0, top=max([0.5] + [y * 1.15 for y in ys]))
    # 5 colas
    for e, xs, ys in serie(j, "colas_listos", t0):
        q = e.get("queue", "").split(".")[0]
        if q in ("rastreo", "facturacion", "notificaciones", "orquestador"):
            a5.plot(xs, ys, color=COLOR[q], label=q)
    a5.axhline(20, color=SEC, lw=0.8, ls="--"); a5.text(0.2, 24, "objetivo KEDA 20/réplica", color=SEC, fontsize=6)
    a5.set_yscale("symlog", linthresh=20)
    a5.set_title("Mensajes listos en cola (escala log. sobre 20)"); a5.set_ylabel("mensajes"); a5.set_ylim(bottom=0); a5.legend(loc="upper left", ncol=2)
    # 6 CPU por servicio (aplicación) y del nodo
    por = {}
    for e, xs, ys in serie(j, "cpu_app_por_pod", t0):
        a = app(e.get("pod"))
        if a in COLOR:
            por.setdefault(a, []).append((e, xs, ys))
    for a, ss in por.items():
        x, y = suma_por_tiempo(ss)
        a6.plot(x, y, color=COLOR[a], label=a)
    for e, xs, ys in serie(j, "cpu_nodo_fraccion", t0):
        a6.plot(xs, [y * 8 for y in ys], color=SEC, lw=1.0, ls="--", label="nodo completo (8 núcleos)")
    a6.set_title("CPU de la aplicación por servicio (suma de Pods)"); a6.set_ylabel("núcleos"); a6.set_ylim(bottom=0)
    a6.legend(ncol=2, loc="upper left")
    for ax in axs.flat:
        rejilla(ax); marcar(ax, fm, eventos)
    for ax in axs[2]:
        ax.set_xlabel("minutos desde el inicio de la carga")
    fig.suptitle(titulo, x=0.01, ha="left", fontsize=8.5, fontweight="bold", color=TEXTO)
    fig.tight_layout(rect=(0, 0, 1, 0.97))
    fig.savefig(salida, dpi=200); plt.close(fig)
    print("->", salida)


def comparar(salida, *corridas):
    """corridas: pares (carpeta, etiqueta). Estilos fijos por orden: inicial, ajuste 1, ajuste 2, control."""
    estilos = ["--", "-", ":", "-."]
    fig, axs2 = plt.subplots(2, 2, figsize=(7.2, 4.4))
    axs = axs2.flatten()
    for (d, etq), ls in zip(corridas, estilos):
        j, t0, fin = cargar(d)
        x, y = max_por_tiempo(serie(j, "replicas_listas", t0, lambda e: e.get("deployment") == "pedidos"))
        axs[0].step(x, y, where="post", color=COLOR["pedidos"], ls=ls, label=etq)
        x, y = max_por_tiempo(serie(j, "replicas_listas", t0, lambda e: e.get("deployment") == "facturacion"))
        axs[1].step(x, y, where="post", color=COLOR["facturacion"], ls=ls, label=etq)
        for e, xs, ys in serie(j, "p95_servidor_post_s", t0):
            axs[2].plot(xs, [y * 1000 for y in ys], color=COLOR["pedidos"], ls=ls, lw=1.1, label=etq)
        tot = suma_por_tiempo(serie(j, "k6_solicitudes_por_s", t0))
        err = dict(zip(*suma_por_tiempo(serie(j, "k6_errores_por_s", t0))))
        axs[3].plot([x for x, y in zip(*tot) if y > 0], [100 * err.get(x, 0) / y for x, y in zip(*tot) if y > 0],
                    color="#ec4647", ls=ls, lw=1.1, label=etq)
    axs[0].set_title("Réplicas de pedidos (HPA)"); axs[1].set_title("Réplicas de facturación (KEDA)")
    axs[2].set_title("p95 POST, servidor, 1 min (ms; tope del histograma 5 s)"); axs[2].axhline(400, color=SEC, lw=0.8, ls=":")
    axs[3].set_title("Tasa de error, cliente k6 (%)")
    for ax in axs:
        ax.axvspan(8, 11.5, color="#9e9e9e", alpha=0.12, lw=0)
    for ax in axs:
        rejilla(ax); ax.set_xlabel("minutos"); ax.legend(loc="upper left"); ax.set_ylim(bottom=0)
    fig.tight_layout(); fig.savefig(salida, dpi=200); plt.close(fig)
    print("->", salida)


if __name__ == "__main__":
    if sys.argv[1] == "--comparar":
        args = sys.argv[3:]
        comparar(os.path.join(sys.argv[2], "t7-pico-antes-despues.png"), *zip(args[0::2], args[1::2]))
    else:
        for d in sys.argv[2:]:
            nombre = os.path.basename(os.path.normpath(d)).rsplit("-", 2)[0]
            figura_perfil(d, os.path.join(sys.argv[1], f"t7-{nombre}.png"), f"Perfil «{nombre}»")
