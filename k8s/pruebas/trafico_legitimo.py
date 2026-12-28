"""Tráfico LEGÍTIMO para ajustar el WAF (Paso 1 de la Tarea 6).

Simula lo que hacen de verdad el portal y las integraciones: inicios de sesión con PKCE,
tokens de cliente, pedidos con direcciones y observaciones escritas por personas, y
consultas. Ninguna solicitud es un ataque: todo lo que el CRS marque aquí es un FALSO
POSITIVO. Resume los códigos de respuesta en JSON.
"""
import collections
import json
import random
import sys
import urllib.error
import urllib.request

import cliente_oidc as oidc

API = "https://api.logiandes.local/api"
random.seed(6)

CLIENTES = ["FARMASUR S.A.", "Distribuidora D'Alessandro Cía. Ltda.", "Farmacias Cruz Azul / Sucursal #12",
            "Comercial O'Higgins & Hijos", "Bodegas \"El Andino\"", "Importadora Kywi - Matriz"]
DIRECCIONES = [
    "Av. Amazonas N24-03 y Colón, Edif. Torres del Norte, piso 3, of. 301",
    "Av. 6 de Diciembre N34-120 y Checa; bodega posterior",
    "Calle 10 de Agosto #45-12, frente al parque (portón negro)",
    "Mz. 5 Villa 12, Cdla. Kennedy Norte - Guayaquil",
    "Km 4 1/2 vía a Daule, Lotización Inmaconsa, galpón 7",
    "Av. Remigio Crespo 3-45 y Agustín Cueva, local 2 (junto a 'La Esquina')",
    "Edificio O'Hara, 2do piso, oficina #204 — recepción",
    "Panamericana Norte km 12, sector El Condado; entrada por la calle de tierra",
]
OBSERVACIONES = [
    "Entregar entre 08:00 - 12:00; llamar antes al 099-123-4567",
    "Recibe: María José O'Brien (bodega). Si no está, dejar con el guardia",
    "Frágil -- no apilar más de 3 cajas",
    "Factura a nombre de 'Distribuidora Andina' / RUC 1790012345001",
    "Pago contra entrega; ref. pedido #4521 (OC-2026/118)",
    "Producto refrigerado: mantener < 8 °C y > 2 °C",
    "Dejar en portería si no hay nadie & avisar por WhatsApp",
    "Cliente pidió: \"entregar SOLO por la puerta lateral\"",
    "Incluir 2 cajas x 12 = 24 unidades; select de muestras gratis para el Dr. Pérez",
    "No tocar el timbre después de las 22h00 (vecinos se quejan)",
    "Recoger devolución del pedido anterior (1 bulto) * confirmar con bodega",
    "Ingreso por la calle Union y Progreso, entre la farmacia y el banco",
]
ZONAS = ["QUITO", "GUAYAQUIL", "CUENCA"]
codigos = collections.Counter()


def llamar(metodo, ruta, token, cuerpo=None):
    datos = json.dumps(cuerpo).encode() if cuerpo is not None else None
    req = urllib.request.Request(API + ruta, data=datos, method=metodo,
                                 headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, context=oidc.CTX, timeout=15) as r:
            codigos[f"{metodo} {ruta.split('?')[0].split('/')[1]} {r.status}"] += 1
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        codigos[f"{metodo} {ruta.split('?')[0].split('/')[1]} {e.code}"] += 1
        return None


def secreto(nombre):
    return open(f"/secretos/{nombre}").read().strip()


tokens = {}
for usuario in ("despachador1", "cliente1", "auditor1"):
    for _ in range(3):              # varios inicios de sesión con PKCE por usuario
        tokens[usuario] = oidc.token_usuario(usuario, secreto(f"usuario_{usuario}"))
        codigos["login PKCE ok"] += 1
for _ in range(5):
    tokens["farmasur"] = oidc.token_cliente("integracion-farmasur", secreto("cliente_farmasur"))
    codigos["token cliente ok"] += 1
tokens["auditoria"] = oidc.token_cliente("integracion-auditoria", secreto("cliente_auditoria"))

ids = []
n = int(sys.argv[1]) if len(sys.argv) > 1 else 60
for i in range(n):
    quien = random.choice(["despachador1", "cliente1", "farmasur"])
    p = llamar("POST", "/pedidos", tokens[quien], {
        "cliente": random.choice(CLIENTES), "zona": random.choice(ZONAS),
        "total": round(random.uniform(15, 2500), 2),
        "direccion": DIRECCIONES[i % len(DIRECCIONES)], "observaciones": OBSERVACIONES[i % len(OBSERVACIONES)]})
    if p:
        ids.append(p["pedido_id"])
for pid in ids:
    quien = random.choice(["despachador1", "cliente1", "farmasur", "auditor1", "auditoria"])
    llamar("GET", f"/pedidos/{pid}", tokens[quien])
    llamar("GET", f"/pedidos?id={pid}", tokens[quien])
for pid in ids[:20]:
    llamar("GET", f"/pedidos/{pid}/factura", tokens["auditoria"])
    llamar("GET", f"/pedidos/{pid}/seguimiento", tokens["auditor1"])
print(json.dumps(dict(sorted(codigos.items())), ensure_ascii=False, indent=1))
