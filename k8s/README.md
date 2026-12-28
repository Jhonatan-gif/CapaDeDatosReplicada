# k8s/ · Borde seguro y comunicación Zero Trust (Tarea 6)

Los servicios de la Tarea 5 en Kubernetes, dentro de una malla Istio con mTLS estricto, detrás de un único borde (Nginx + ModSecurity + OWASP CRS) y con identidad OIDC en Keycloak.

```
Internet ──TLS 1.2/1.3──▶ borde (ns borde, SA gateway)          ◀── Keycloak (ns identidad)
                          Nginx + ModSecurity + CRS 4.32                OIDC, realm logiandes
                          límite por IP · 401 sin token                 BD en PostgreSQL T3
                                 │ mTLS (identidad gateway)                 ▲ JWKS (HTTPS)
                                 ▼                                          │
              ┌──────────── ns logiandes · mTLS STRICT · denegar por defecto ─┐
              │ pedidos ── JWT: firma, iss, aud, exp + rol (sidecar) ◀── istiod
              │   ├──▶ facturación (solo svc-pedidos)                        │
              │   └──▶ rastreo     (solo svc-pedidos)                        │
              │ orquestador ×2 · notificaciones (sin entradas)               │
              └── salida REGISTRY_ONLY: RabbitMQ 10.0.13.11-13:5671 · HAProxy 10.0.11.10:5432
```

| Carpeta | Contenido |
|---|---|
| `cluster/` | `kind-logiandes.yaml` (1 nodo, 127.0.0.1:443 → NodePort 30443) e `istio.yaml` (perfil minimal, bitácora JSON con identidad, `REGISTRY_ONLY`) |
| `base/` | Namespaces, una ServiceAccount + Deployment por servicio y `ServiceEntry` de salida |
| `borde/` | `nginx-borde.conf.template`, exclusiones del CRS y `borde.yaml` |
| `identidad/` | `keycloak.yaml` y `realm-logiandes.json` (secretos como `${VARIABLE}`) |
| `seguridad/` | `mtls-estricto.yaml`, `jwt.yaml` y `autorizacion.yaml` |
| `pruebas/` | Cliente OIDC (PKCE y credenciales de cliente), tráfico legítimo, resumen del WAF, ráfaga k6 y `plan-seguridad.sh` |
| `scripts/` | Secretos, certificados, base de Keycloak, instalación de Istio, `crear-secretos-k8s.sh` y `levantar.sh` |
| `evidencias/` | `paso1-waf/` (ajuste del WAF), `paso4-pruebas-*` (plan de pruebas) |

## Levantar

```bash
cd data && docker compose up -d && cd ..                 # T3
cd messaging && docker compose up -d && cd ..            # T5 (RabbitMQ)
bash services/scripts/preparar-bd.sh                     # T5 (esquemas)
ISTIOCTL=/ruta/a/istioctl bash k8s/scripts/levantar.sh   # T6
bash k8s/pruebas/plan-seguridad.sh                       # 23 pruebas con evidencias
```

## Secretos

Nada de esto va al repositorio; `.gitignore` excluye `k8s/.secretos/` y `k8s/tls/generados/`.

- `k8s/.secretos/`: contraseña de la base de Keycloak, administrador de Keycloak, secretos de los clientes confidenciales y contraseñas de los usuarios de prueba.
- `k8s/tls/generados/`: CA y claves privadas del borde y de Keycloak.

`crear-secretos-k8s.sh` crea con esos archivos los `Secret` de Kubernetes. Los servicios reutilizan los de `messaging/.secretos` y `services/.secretos`.
