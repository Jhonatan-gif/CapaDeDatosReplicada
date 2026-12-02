#!/usr/bin/env python3
"""Generador de carga · LogiAndes · Tarea 3 (reutilizable en Tarea 5 y Proyecto Final).

Inserta registros con identificador secuencial en prueba_failover a través del punto
de acceso rw (HAProxy) y registra cada intento:

  carga.csv       t_epoch, id, ok, latencia_ms, error   (t_epoch = instante de la respuesta)
  ultimo_ack.txt  último id CONFIRMADO por la base (commit devuelto al cliente)
  fin.json        resumen al terminar (lo usa el orquestador para saber que acabó)

Cada intento usa un id nuevo (aunque el anterior fallara) para que nunca haya dudas de
si un id confirmado se reintentó: el conjunto de ids con ok=1 es exactamente lo que la
base prometió conservar. La conexión viene de las variables PG* (TLS verify-full).
"""
import argparse
import csv
import json
import os
import time

import psycopg


def conectar():
    return psycopg.connect(
        autocommit=True,            # cada INSERT es una transacción: commit == ack
        connect_timeout=2,
        application_name="generador_carga",
        keepalives=1, keepalives_idle=2, keepalives_interval=1, keepalives_count=2,
    )


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--salida", required=True, help="directorio de evidencias del experimento")
    p.add_argument("--duracion", type=float, default=120, help="segundos")
    p.add_argument("--tasa", type=float, default=50, help="escrituras por segundo objetivo")
    p.add_argument("--inicio", type=int, default=1, help="primer id")
    a = p.parse_args()

    os.makedirs(a.salida, exist_ok=True)
    f_csv = open(os.path.join(a.salida, "carga.csv"), "w", newline="", buffering=1)
    w = csv.writer(f_csv)
    w.writerow(["t_epoch", "id", "ok", "latencia_ms", "error"])
    f_ack = open(os.path.join(a.salida, "ultimo_ack.txt"), "w")

    def anotar_ack(i):
        f_ack.seek(0); f_ack.write(f"{i}\n"); f_ack.truncate(); f_ack.flush()

    intervalo = 1.0 / a.tasa
    t_inicio = time.time()
    t_fin = t_inicio + a.duracion
    prox = time.monotonic()
    siguiente_id = a.inicio
    conn = None
    ok = errores = 0
    ultimo_ack = None

    while time.time() < t_fin:
        espera = prox - time.monotonic()
        if espera > 0:
            time.sleep(espera)
        prox += intervalo
        if time.monotonic() - prox > 1:        # tras una caída no se dispara una ráfaga
            prox = time.monotonic()

        i = siguiente_id
        siguiente_id += 1
        try:
            if conn is None or conn.closed:
                conn = conectar()
            t0 = time.perf_counter()
            conn.execute("INSERT INTO prueba_failover (id) VALUES (%s)", (i,))
            lat = (time.perf_counter() - t0) * 1000
            ahora = time.time()
            w.writerow([f"{ahora:.6f}", i, 1, f"{lat:.3f}", ""])
            anotar_ack(i)
            ultimo_ack = i
            ok += 1
        except psycopg.Error as e:
            ahora = time.time()
            msg = (type(e).__name__ + ": " + str(e).splitlines()[0])[:120] if str(e) else type(e).__name__
            w.writerow([f"{ahora:.6f}", i, 0, "", msg])
            errores += 1
            try:
                if conn is not None:
                    conn.close()
            except Exception:
                pass
            conn = None
            time.sleep(0.05)

    resumen = {"t_inicio": t_inicio, "t_fin": time.time(), "tasa_objetivo": a.tasa,
               "escrituras_ok": ok, "intentos_fallidos": errores, "ultimo_ack": ultimo_ack}
    f_csv.close(); f_ack.close()
    with open(os.path.join(a.salida, "fin.json"), "w") as f:
        json.dump(resumen, f, indent=2)
    print(json.dumps(resumen))


if __name__ == "__main__":
    main()
