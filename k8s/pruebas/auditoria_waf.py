"""Extrae del registro del borde (stdin) las transacciones de ModSecurity cuya URI o cuerpo
contiene un marcador, con las reglas del CRS que actuaron.   uso: ... | python auditoria_waf.py <marcador>"""
import json
import sys

marcador = sys.argv[1]
for linea in sys.stdin:
    if '"transaction"' not in linea or marcador not in linea:
        continue
    t = json.loads(linea[linea.index("{"):])["transaction"]
    print(f'--- transacción {t["unique_id"]}  {t["time_stamp"]}  cliente {t["client_ip"]}')
    print(f'    {t["request"]["method"]} {t["request"]["uri"][:160]}')
    print(f'    respuesta {t["response"]["http_code"]}  motor={t["producer"]["secrules_engine"]}')
    for m in t.get("messages", []):
        d = m["details"]
        print(f'    regla {d["ruleId"]:>6}  {m["message"][:80]}  {d.get("data", "")[:90]}')
