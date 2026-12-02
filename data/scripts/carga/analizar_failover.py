#!/usr/bin/env python3
"""Calcula RTO, RPO y latencia p95 de un experimento de conmutación por error.

Entrada (en --dir): carga.csv, fin.json (generador) y eventos.json (orquestador:
t_caida = instante, en el reloj del cliente, justo ANTES del kill).

Definiciones (Guía 3 / Figura 2):
  RTO medido = t(primera escritura confirmada tras la caída) - t_caida
  RPO medido = ids confirmados al cliente que NO existen en el nuevo primario
               (se expresa en nº de escrituras y como ventana de tiempo)
  p95        = percentil 95 de la latencia de INSERT+commit en régimen estable (antes de la caída)

Salida: resultados.json, resumen.md y figura_failover.png en el mismo directorio.
"""
import argparse
import csv
import json
import os
import statistics

import psycopg


def p95(valores):
    if len(valores) < 2:
        return valores[0] if valores else None
    return statistics.quantiles(valores, n=100, method="inclusive")[94]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", required=True)
    d = ap.parse_args().dir

    filas = []
    with open(os.path.join(d, "carga.csv")) as f:
        for r in csv.DictReader(f):
            filas.append({"t": float(r["t_epoch"]), "id": int(r["id"]), "ok": r["ok"] == "1",
                          "lat": float(r["latencia_ms"]) if r["latencia_ms"] else None,
                          "error": r["error"]})
    ev = json.load(open(os.path.join(d, "eventos.json")))
    fin = json.load(open(os.path.join(d, "fin.json")))
    t_caida = float(ev["t_caida"])
    t_caida_fin = float(ev.get("t_caida_confirmada", t_caida))

    ok = [r for r in filas if r["ok"]]
    antes = [r for r in ok if r["t"] < t_caida]
    # Tras t_caida_confirmada el antiguo primario ya está muerto: toda confirmación
    # posterior la dio el nuevo primario.
    despues = [r for r in ok if r["t"] > t_caida_fin]
    ultimo_ok_antiguo = max((r["t"] for r in ok if r["t"] <= t_caida_fin), default=None)
    primera_nueva = min((r["t"] for r in despues), default=None)
    rto = (primera_nueva - t_caida) if primera_nueva else None

    # RPO: comparar el conjunto de ids confirmados con lo que existe en el nuevo primario
    confirmados = [r["id"] for r in ok]
    with psycopg.connect(connect_timeout=5) as c:
        nodo = c.execute("SELECT inet_server_addr()::text, pg_is_in_recovery()").fetchone()
        existentes = {x[0] for x in c.execute(
            "SELECT id FROM prueba_failover WHERE id = ANY(%s)", (confirmados,)).fetchall()}
        filas_tabla = c.execute("SELECT count(*) FROM prueba_failover").fetchone()[0]
    perdidos = sorted(set(confirmados) - existentes)
    t_por_id = {r["id"]: r["t"] for r in ok}
    # Ventana de datos perdidos: desde el primer ack perdido hasta el último, más un intervalo
    # entre escrituras (cada escritura representa 1/tasa s de actividad).
    intervalo = 1.0 / float(fin.get("tasa_objetivo") or 50)
    ventana_rpo = (max(t_por_id[i] for i in perdidos) - min(t_por_id[i] for i in perdidos) + intervalo) if perdidos else 0.0

    # Consulta del enunciado (válida si los ids confirmados fueran contiguos)
    ultimo_ack = fin.get("ultimo_ack")

    res = {
        "experimento": os.path.basename(os.path.normpath(d)),
        "modo": ev["modo"],
        "retardo_ms_primario_a_replicas": ev.get("retardo_ms_primario_a_replicas", 0),
        "primario_antiguo": ev.get("primario_antiguo"),
        "primario_nuevo": ev.get("primario_nuevo"),
        "tasa_objetivo_wps": fin.get("tasa_objetivo"),
        "escrituras_confirmadas": len(ok),
        "intentos_fallidos": sum(1 for r in filas if not r["ok"]),
        "rto_s": round(rto, 3) if rto is not None else None,
        "indisponibilidad_observada_s": round(primera_nueva - ultimo_ok_antiguo, 3)
            if primera_nueva and ultimo_ok_antiguo else None,
        "rpo_escrituras_perdidas": len(perdidos),
        "rpo_ids_perdidos": perdidos[:200],
        "rpo_ventana_s": round(ventana_rpo, 3),
        "p95_ms_antes": round(p95([r["lat"] for r in antes]), 2) if antes else None,
        "p50_ms_antes": round(statistics.median([r["lat"] for r in antes]), 2) if antes else None,
        "p95_ms_despues": round(p95([r["lat"] for r in despues]), 2) if despues else None,
        "ultimo_ack_cliente": ultimo_ack,
        "filas_en_nuevo_primario": filas_tabla,
        "nodo_verificado": {"ip": nodo[0], "en_recuperacion": nodo[1]},
    }
    with open(os.path.join(d, "resultados.json"), "w") as f:
        json.dump(res, f, indent=2, ensure_ascii=False)

    with open(os.path.join(d, "resumen.md"), "w", encoding="utf-8") as f:
        f.write(f"# {res['experimento']}\n\n")
        f.write("| Métrica | Valor |\n|---|---|\n")
        for k in ["modo", "retardo_ms_primario_a_replicas", "primario_antiguo", "primario_nuevo", "escrituras_confirmadas",
                  "intentos_fallidos", "rto_s", "indisponibilidad_observada_s",
                  "rpo_escrituras_perdidas", "rpo_ventana_s", "p50_ms_antes", "p95_ms_antes",
                  "p95_ms_despues", "ultimo_ack_cliente", "filas_en_nuevo_primario"]:
            f.write(f"| {k} | {res[k]} |\n")
        if perdidos:
            f.write(f"\nIds confirmados y perdidos (primeros 200): {perdidos[:200]}\n")

    graficar(d, filas, t_caida, primera_nueva, res)
    print(json.dumps(res, indent=2, ensure_ascii=False))


def graficar(d, filas, t_caida, primera_nueva, res):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    t0 = min(r["t"] for r in filas)
    dur = int(max(r["t"] for r in filas) - t0) + 1
    por_seg = [0] * dur
    for r in filas:
        if r["ok"]:
            por_seg[int(r["t"] - t0)] += 1

    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(10, 6.5), sharex=True,
                                   gridspec_kw={"height_ratios": [3, 2]})
    ax1.plot(range(dur), por_seg, color="#3d6b85", lw=1.8, label="escrituras confirmadas")
    xc = t_caida - t0
    ax1.axvline(xc, color="#b03a2e", ls="--", lw=1.8)
    ax1.text(xc - 1, max(por_seg) * 1.05, f"kill del primario ({res['primario_antiguo']})",
             color="#b03a2e", ha="right")
    if primera_nueva:
        xn = primera_nueva - t0
        ax1.axvline(xn, color="#3f7d4e", ls="--", lw=1.8)
        ax1.text(xn + 1, max(por_seg) * 1.05, f"nuevo primario ({res['primario_nuevo']})",
                 color="#3f7d4e")
        ax1.annotate("", xy=(xn, max(por_seg) * 0.55), xytext=(xc, max(por_seg) * 0.55),
                     arrowprops=dict(arrowstyle="<->", color="#7b2432", lw=2))
        ax1.text((xc + xn) / 2, max(por_seg) * 0.6, f"RTO = {res['rto_s']:.1f} s",
                 ha="center", color="#7b2432", fontweight="bold")
    ax1.set_ylabel("Escrituras/s")
    ax1.set_ylim(0, max(por_seg) * 1.2)
    extra = f" + {res['retardo_ms_primario_a_replicas']} ms a réplicas" if res["retardo_ms_primario_a_replicas"] else ""
    ax1.set_title(f"Conmutación por error · modo {res['modo']}{extra} · "
                  f"RPO = {res['rpo_escrituras_perdidas']} escrituras confirmadas perdidas")
    ax1.grid(alpha=.3)
    ax1.legend(loc="lower right")

    xs = [r["t"] - t0 for r in filas if r["ok"]]
    ys = [r["lat"] for r in filas if r["ok"]]
    ax2.scatter(xs, ys, s=4, color="#3d6b85", alpha=.6)
    if res["p95_ms_antes"]:
        ax2.axhline(res["p95_ms_antes"], color="#c08a2e", ls=":",
                    label=f"p95 estable = {res['p95_ms_antes']} ms")
    ax2.axhline(400, color="#b03a2e", ls=":", label="objetivo API 400 ms")
    ax2.set_yscale("log")
    ax2.set_ylabel("Latencia INSERT (ms)")
    ax2.set_xlabel("Tiempo desde el inicio de la carga (s)")
    ax2.grid(alpha=.3)
    ax2.legend(loc="upper right", fontsize=8)
    fig.tight_layout()
    fig.savefig(os.path.join(d, "figura_failover.png"), dpi=150)


if __name__ == "__main__":
    main()
