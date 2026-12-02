#!/usr/bin/env python3
"""Construye la Tabla 1 (objetivos vs. medidos) a partir de las evidencias.

Toma el experimento más reciente de cada tipo:
  evidencias/failover-async-*/resultados.json
  evidencias/failover-sync-*/resultados.json
  evidencias/pitr-*/resultados.json
y escribe evidencias/tabla1.md.
"""
import glob
import json
import os

EV = os.environ.get("EVIDENCIAS", "/trabajo/evidencias")

# Objetivos de la Tarea 1
OBJ_RTO_S = 15 * 60          # Tabla 3 Tarea 1: BD transaccional, falla de AZ
OBJ_CONMUTACION_S = 60        # ADR-0002: criterio de la prueba de caos
OBJ_RTO_PITR_S = 4 * 3600     # Tabla 3: restauración desde respaldo (escenario backup/restore)
OBJ_RPO_PITR_S = 15 * 60
OBJ_RPO_S = 60
OBJ_P95_MS = 400


def ultimo(patron):
    archivos = sorted(glob.glob(os.path.join(EV, patron, "resultados.json")))
    return json.load(open(archivos[-1])) if archivos else None


def fmt(v, suf=""):
    return "pendiente" if v is None else f"{v}{suf}"


def cumple(*conds):
    conds = [c for c in conds if c is not None]
    if not conds:
        return "pendiente"
    return "Sí" if all(conds) else "No"


a, s, p = ultimo("failover-async-*"), ultimo("failover-sync-*"), ultimo("pitr-*")
g = lambda r, k: r.get(k) if r else None

rto_a, rto_s = g(a, "rto_s"), g(s, "rto_s")
rpo_a, rpo_s = g(a, "rpo_ventana_s"), g(s, "rpo_ventana_s")
pa, ps = g(a, "p95_ms_antes"), g(s, "p95_ms_antes")
rto_p, rpo_p = g(p, "rto_restauracion_s"), g(p, "rpo_ventana_s")

lin = lambda v, o: None if v is None else v <= o

filas = [
    ("RTO ante caída del primario", "≤ 15 min (conmutación ≤ 60 s, ADR-0002)", fmt(rto_a, " s"), fmt(rto_s, " s"),
     cumple(lin(rto_a, OBJ_CONMUTACION_S), lin(rto_s, OBJ_CONMUTACION_S))),
    ("RPO ante caída del primario", "≤ 1 min",
     f"{fmt(g(a,'rpo_escrituras_perdidas'))} escrituras ({fmt(rpo_a,' s')})",
     f"{fmt(g(s,'rpo_escrituras_perdidas'))} escrituras ({fmt(rpo_s,' s')})",
     cumple(lin(rpo_a, OBJ_RPO_S), lin(rpo_s, OBJ_RPO_S))),
    ("Latencia p95 de escritura", "< 400 ms (API)", fmt(pa, " ms"), fmt(ps, " ms"),
     cumple(None if pa is None else pa < OBJ_P95_MS, None if ps is None else ps < OBJ_P95_MS)),
    ("RTO de restauración PITR", "≤ 4 h (backup/restore, Tabla 3)", fmt(rto_p, " s"), "—", cumple(lin(rto_p, OBJ_RTO_PITR_S))),
    ("RPO de restauración PITR", "≤ 15 min (Tabla 3)",
     f"{fmt(g(p,'transacciones_perdidas'))} tx ({fmt(rpo_p,' s')})", "—", cumple(lin(rpo_p, OBJ_RPO_PITR_S))),
]

with open(os.path.join(EV, "tabla1.md"), "w", encoding="utf-8") as f:
    f.write("# Tabla 1. Objetivos (Tarea 1) frente a valores medidos\n\n")
    f.write("| Prueba | Objetivo (Tarea 1) | Medido (asíncrono) | Medido (síncrono) | ¿Cumple? | Acción si no cumple |\n")
    f.write("|---|---|---|---|---|---|\n")
    for fila in filas:
        f.write("| " + " | ".join(fila) + " | |\n")
    f.write("\nFuentes: " + ", ".join(r["experimento"] for r in (a, s, p) if r) + "\n")
print(open(os.path.join(EV, "tabla1.md"), encoding="utf-8").read())
