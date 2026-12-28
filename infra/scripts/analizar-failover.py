#!/usr/bin/env python3
"""Resume evidencia-failover.log: solicitudes fallidas, tiempo de retiro y de reincorporación.

Uso: python3 analizar-failover.py evidencia-failover.log nodo-app-1-us-east-1a
"""
import sys
from datetime import datetime


def ts(h):
    return datetime.strptime(h, "%H:%M:%S.%f" if "." in h else "%H:%M:%S")


def main(path, nodo):
    filas, eventos = [], {}
    for linea in open(path, encoding="utf-8"):
        p = linea.split()
        if linea.startswith("# EVENTO") and len(p) >= 4:
            eventos.setdefault(p[3], ts(p[2]))
        elif not linea.startswith("#") and len(p) >= 4:
            filas.append((ts(p[0]), p[1], float(p[2].rstrip("s")), p[3]))

    total = len(filas)
    fallidas = [f for f in filas if not f[1].startswith(("2", "3"))]
    lentas = [f for f in filas if f[2] >= 0.5 and f[1].startswith("2")]
    print(f"Solicitudes totales: {total}")
    print(f"Solicitudes fallidas (código != 2xx/3xx): {len(fallidas)} ({100 * len(fallidas) / max(total, 1):.2f} %)")
    for f in fallidas:
        print(f"  {f[0]:%H:%M:%S.%f} código={f[1]} t={f[2]:.3f}s")
    print(f"Respuestas exitosas lentas (>= 0,5 s, posible reintento/redispatch): {len(lentas)}")

    caida = eventos.get("destroy-inicio")
    if caida:
        fin = eventos.get("apply-inicio", datetime.max)
        despues = [f for f in filas if caida <= f[0] < fin]
        ultima = max((f[0] for f in despues if f[3] == nodo), default=None)
        if ultima:
            print(f"Última respuesta de {nodo} tras iniciar el destroy: {ultima:%H:%M:%S}")
        # Retiro efectivo: desde la primera anomalía (falla o lentitud) hasta la última.
        anomalias = [f[0] for f in despues if not f[1].startswith("2") or f[2] >= 0.5]
        if anomalias:
            print(f"Ventana de anomalías: {anomalias[0]:%H:%M:%S} -> {anomalias[-1]:%H:%M:%S} "
                  f"= {(anomalias[-1] - anomalias[0]).total_seconds():.1f} s (≈ tiempo de retiro del nodo)")
        else:
            print("Sin anomalías visibles: el retiro fue transparente para el cliente.")
    apply_ini, vuelta = eventos.get("apply-inicio"), eventos.get("nodo-reincorporado")
    if apply_ini and vuelta:
        print(f"Reincorporación: {(vuelta - apply_ini).total_seconds():.0f} s desde 'tofu apply' "
              f"hasta la primera respuesta de {nodo}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
