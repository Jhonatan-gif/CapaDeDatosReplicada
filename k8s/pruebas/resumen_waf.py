"""Resume el registro de auditoría JSON de ModSecurity (stdin) por regla del CRS.

Por cada regla: cuántas transacciones la dispararon, en qué ruta, contra qué variable,
nivel de paranoia y si la transacción superó el umbral de bloqueo (regla 949110/980170).
  kubectl logs deploy/borde -c nginx | python resumen_waf.py [--detalle]
"""
import collections
import json
import re
import sys

reglas = collections.defaultdict(lambda: {"n": 0, "rutas": collections.Counter(), "vars": collections.Counter(),
                                          "pl": "", "msg": ""})
transacciones = bloqueos = 0
detalle = []
for linea in sys.stdin:
    if '"transaction"' not in linea:
        continue
    try:
        t = json.loads(linea[linea.index("{"):])["transaction"]
    except (ValueError, KeyError):
        continue
    transacciones += 1
    ruta = re.sub(r"[0-9a-f]{8}-[0-9a-f-]{27}", "<id>", t["request"]["uri"].split("?")[0])
    ids = []
    for m in t.get("messages", []):
        d = m.get("details", {})
        rid = d.get("ruleId", "?")
        if rid in ("949110", "980170", "959100", "980140"):
            if rid == "949110":
                bloqueos += 1
            continue
        tags = d.get("tags", [])
        pl = next((x.split("/")[1] for x in tags if x.startswith("paranoia-level/")), "1")
        var = re.search(r"against variable `([^']+)'", d.get("match", ""))
        r = reglas[rid]
        r["n"] += 1; r["rutas"][f'{t["request"]["method"]} {ruta}'] += 1
        r["vars"][var.group(1) if var else "?"] += 1; r["pl"] = pl; r["msg"] = m.get("message", "")
        ids.append(rid)
    detalle.append(f'{t["response"]["http_code"]} {t["request"]["method"]} {ruta} reglas={",".join(ids)}')

print(f"Transacciones con alertas: {transacciones}   superaron el umbral (949110): {bloqueos}")
print(f"{'regla':>7} {'PL':>2} {'veces':>5}  mensaje / ruta / variable")
for rid, r in sorted(reglas.items(), key=lambda x: (-x[1]["n"], x[0])):
    print(f"{rid:>7} {r['pl']:>2} {r['n']:>5}  {r['msg'][:90]}")
    for ruta, k in r["rutas"].most_common(3):
        print(f"{'':>17}ruta: {ruta} ({k})")
    for v, k in r["vars"].most_common(4):
        print(f"{'':>17}variable: {v} ({k})")
if "--detalle" in sys.argv:
    print("\n".join(detalle))
