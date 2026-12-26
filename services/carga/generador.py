"""Generador de carga sostenida contra la API de pedidos.

    python -m carga.generador --tasa 50 --duracion 300 --salida /evidencias/carga.json

Mezcla de pedidos (para ejercitar los caminos de la SAGA):
  ~92 %  clientes corporativos en QUITO / GUAYAQUIL / CUENCA  -> CONFIRMADO
  ~3 %   zona GALAPAGOS (sin flota)                           -> VehiculoNoDisponible -> CANCELADO
  ~4,5 % cliente MOROSO-*                                     -> FacturaRechazada -> LiberarVehiculo -> CANCELADO
  ~0,5 % cliente RUC-SRI-CAIDO                                -> reintentos -> DLQ -> tiempo límite -> CANCELADO
"""
import argparse
import http.client
import json
import queue
import random
import threading
import time


def pedido():
    r = random.random()
    if r < 0.03:
        return {"cliente": f"CORP-{random.randint(1, 40):02d}", "zona": "GALAPAGOS", "total": 85.0}
    if r < 0.075:
        return {"cliente": f"MOROSO-{random.randint(1, 5)}", "zona": "QUITO", "total": 40.0}
    if r < 0.08:
        return {"cliente": "RUC-SRI-CAIDO", "zona": "CUENCA", "total": 55.5}
    return {"cliente": f"CORP-{random.randint(1, 40):02d}",
            "zona": random.choice(["QUITO", "GUAYAQUIL", "CUENCA"]),
            "total": round(random.uniform(5, 300), 2)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="pedidos")
    ap.add_argument("--puerto", type=int, default=8080)
    ap.add_argument("--tasa", type=float, default=50)
    ap.add_argument("--duracion", type=int, default=300)
    ap.add_argument("--hilos", type=int, default=16)
    ap.add_argument("--salida", default="/evidencias/carga.json")
    a = ap.parse_args()

    trabajos = queue.Queue()
    bloqueo = threading.Lock()
    res = {"enviados": 0, "aceptados": 0, "rechazados": 0, "errores": 0, "latencias_ms": [],
           "por_segundo": {}, "codigos": {}}

    def trabajador():
        con = None
        while True:
            t = trabajos.get()
            if t is None:
                return
            cuerpo = json.dumps(pedido())
            inicio = time.perf_counter()
            codigo = "error"
            for _ in range(2):   # un reintento si la conexión keep-alive se cerró
                try:
                    if con is None:
                        con = http.client.HTTPConnection(a.host, a.puerto, timeout=10)
                    con.request("POST", "/pedidos", cuerpo, {"Content-Type": "application/json"})
                    r = con.getresponse()
                    r.read()
                    codigo = r.status
                    break
                except (OSError, http.client.HTTPException):
                    con = None
            ms = (time.perf_counter() - inicio) * 1000
            seg = int(t)
            with bloqueo:
                res["enviados"] += 1
                res["codigos"][str(codigo)] = res["codigos"].get(str(codigo), 0) + 1
                if codigo == 201:
                    res["aceptados"] += 1
                    res["latencias_ms"].append(ms)
                elif codigo == "error":
                    res["errores"] += 1
                else:
                    res["rechazados"] += 1
                ps = res["por_segundo"].setdefault(seg, [0, 0])
                ps[0] += 1
                ps[1] += codigo == 201

    hilos = [threading.Thread(target=trabajador, daemon=True) for _ in range(a.hilos)]
    for h in hilos:
        h.start()
    total = int(a.tasa * a.duracion)
    t0 = time.time()
    print(f"inicio {time.strftime('%H:%M:%S')} · {total} pedidos a {a.tasa}/s", flush=True)
    for i in range(total):
        objetivo = t0 + i / a.tasa
        espera = objetivo - time.time()
        if espera > 0:
            time.sleep(espera)
        trabajos.put(objetivo - t0)
        if i and i % int(a.tasa * 30) == 0:
            print(f"  t={int(time.time() - t0)}s encolados={i} aceptados={res['aceptados']}", flush=True)
    for _ in hilos:
        trabajos.put(None)
    for h in hilos:
        h.join()
    dur = time.time() - t0
    lat = sorted(res["latencias_ms"])
    p = lambda q: round(lat[min(len(lat) - 1, int(q * len(lat)))], 1) if lat else None  # noqa: E731
    resumen = {k: res[k] for k in ("enviados", "aceptados", "rechazados", "errores", "codigos")}
    resumen.update({"duracion_s": round(dur, 1), "tasa_efectiva": round(res["enviados"] / dur, 2),
                    "latencia_ms": {"p50": p(0.5), "p95": p(0.95), "p99": p(0.99), "max": round(lat[-1], 1) if lat else None},
                    "inicio": time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(t0)),
                    "por_segundo": {str(k): v for k, v in sorted(res["por_segundo"].items())}})
    with open(a.salida, "w", encoding="utf-8") as f:
        json.dump(resumen, f, indent=1)
    print(json.dumps({k: v for k, v in resumen.items() if k != "por_segundo"}, indent=1), flush=True)


if __name__ == "__main__":
    main()
