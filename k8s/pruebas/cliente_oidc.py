"""Cliente OIDC de pruebas (Tarea 6). Obtiene tokens de Keycloak A TRAVÉS DEL BORDE.

  python cliente_oidc.py cliente  <client_id> <archivo_secreto>     # credenciales de cliente
  python cliente_oidc.py usuario  <usuario>   <archivo_contraseña>  # código de autorización + PKCE (S256)
  python cliente_oidc.py alterar  <token>      # cambia un carácter de la firma
  python cliente_oidc.py claims   <token>      # muestra iss, aud, exp, roles

Los nombres api/auth.logiandes.local se dirigen al NodePort del borde (variable BORDE=ip:puerto),
sin tocar /etc/hosts; el certificado se verifica con la CA del laboratorio (CA=/ca/ca.crt).
"""
import base64
import hashlib
import html
import http.cookiejar
import json
import os
import re
import secrets
import socket
import ssl
import sys
import time
import urllib.parse
import urllib.request

BORDE = os.environ.get("BORDE", "172.19.0.7:30443")
_IP, _PUERTO = BORDE.split(":")
_original = socket.create_connection


def _hacia_borde(direccion, *a, **k):
    host, puerto = direccion
    if host.endswith(".logiandes.local") and int(puerto) == 443:
        direccion = (_IP, int(_PUERTO))
    return _original(direccion, *a, **k)


socket.create_connection = _hacia_borde
CTX = ssl.create_default_context(cafile=os.environ.get("CA", "/ca/ca.crt"))
KC = "https://auth.logiandes.local/realms/logiandes/protocol/openid-connect"
REDIRECCION = "https://portal.logiandes.local/callback"


class SinRedireccion(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


def _post(url, datos):
    req = urllib.request.Request(url, data=urllib.parse.urlencode(datos).encode(), method="POST")
    with urllib.request.urlopen(req, context=CTX, timeout=15) as r:
        return json.loads(r.read())


def token_cliente(client_id, secreto):
    return _post(f"{KC}/token", {"grant_type": "client_credentials", "client_id": client_id,
                                 "client_secret": secreto})["access_token"]


def token_usuario(usuario, clave):
    verificador = secrets.token_urlsafe(64)
    reto = base64.urlsafe_b64encode(hashlib.sha256(verificador.encode()).digest()).rstrip(b"=").decode()
    estado = secrets.token_urlsafe(16)
    jar = http.cookiejar.CookieJar()
    abrir = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar),
                                        urllib.request.HTTPSHandler(context=CTX), SinRedireccion)
    q = urllib.parse.urlencode({"client_id": "portal-logiandes", "response_type": "code", "scope": "openid",
                                "redirect_uri": REDIRECCION, "state": estado,
                                "code_challenge": reto, "code_challenge_method": "S256"})
    pagina = abrir.open(f"{KC}/auth?{q}", timeout=15).read().decode()
    accion = html.unescape(re.search(r'action="([^"]+)"', pagina).group(1))
    datos = urllib.parse.urlencode({"username": usuario, "password": clave, "credentialId": ""}).encode()
    try:
        abrir.open(urllib.request.Request(accion, data=datos, method="POST"), timeout=15)
        raise SystemExit("el login no redirigió (¿credenciales?)")
    except urllib.error.HTTPError as e:
        if e.code != 302:
            raise
        destino = urllib.parse.urlsplit(e.headers["Location"])
    params = urllib.parse.parse_qs(destino.query)
    assert params["state"][0] == estado, "state no coincide"
    return _post(f"{KC}/token", {"grant_type": "authorization_code", "client_id": "portal-logiandes",
                                 "code": params["code"][0], "redirect_uri": REDIRECCION,
                                 "code_verifier": verificador})["access_token"]


def claims(token):
    cuerpo = token.split(".")[1]
    p = json.loads(base64.urlsafe_b64decode(cuerpo + "=" * (-len(cuerpo) % 4)))
    return {"iss": p["iss"], "aud": p.get("aud"), "azp": p.get("azp"), "usuario": p.get("preferred_username"),
            "roles": p.get("realm_access", {}).get("roles"), "exp_en_s": p["exp"] - int(time.time())}


if __name__ == "__main__":
    modo = sys.argv[1]
    if modo == "cliente":
        print(token_cliente(sys.argv[2], open(sys.argv[3]).read().strip()))
    elif modo == "usuario":
        print(token_usuario(sys.argv[2], open(sys.argv[3]).read().strip()))
    elif modo == "alterar":   # mismo encabezado y cuerpo, firma con un carácter cambiado
        cabecera, cuerpo, firma = sys.argv[2].split(".")
        print(f"{cabecera}.{cuerpo}.{firma[:10]}{'A' if firma[10] != 'A' else 'B'}{firma[11:]}")
    elif modo == "claims":
        print(json.dumps(claims(sys.argv[2]), ensure_ascii=False))
