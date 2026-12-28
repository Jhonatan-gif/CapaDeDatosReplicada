"""Cliente legítimo concurrente durante la ráfaga (otra IP): N solicitudes/s durante S segundos.
   uso: python cliente_legitimo.py <token> <pedido_id> [rps=2] [segundos=30]"""
import collections
import json
import sys
import time
import urllib.error
import urllib.request

import cliente_oidc as oidc

token, pid = sys.argv[1], sys.argv[2]
rps = float(sys.argv[3]) if len(sys.argv) > 3 else 2
segundos = int(sys.argv[4]) if len(sys.argv) > 4 else 30
codigos, lat = collections.Counter(), []
fin = time.time() + segundos
while time.time() < fin:
    t0 = time.time()
    req = urllib.request.Request(f"https://api.logiandes.local/api/pedidos/{pid}",
                                 headers={"Authorization": f"Bearer {token}"})
    try:
        with urllib.request.urlopen(req, context=oidc.CTX, timeout=10) as r:
            r.read(); codigos[r.status] += 1
    except urllib.error.HTTPError as e:
        codigos[e.code] += 1
    except OSError:
        codigos["error_red"] += 1
    lat.append((time.time() - t0) * 1000)
    time.sleep(max(0, 1 / rps - (time.time() - t0)))
lat.sort()
print(json.dumps({"solicitudes": len(lat), "codigos": {str(k): v for k, v in codigos.items()},
                  "p50_ms": round(lat[len(lat) // 2], 1), "p95_ms": round(lat[int(len(lat) * 0.95) - 1], 1),
                  "max_ms": round(lat[-1], 1)}))
