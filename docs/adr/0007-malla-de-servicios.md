# ADR 0007 · Malla de servicios: Istio con mTLS estricto y autorización por identidad

- **Estado:** Aceptado · Tarea 6 (27-12-2026)
- **Decisores:** equipo de arquitectura de LogiAndes (autor: J. Tipán)
- **Relacionado con:** ADR-0003 (modelo de despliegue), ADR-0006 (SAGA orquestada), ADR-0007b (dónde se valida el JWT), ADR-0007c (nivel de paranoia del CRS), Tarea 6 (`k8s/`)

## Contexto

En la Tarea 5 los servicios de LogiAndes se comunican sobre todo por RabbitMQ, con TLS y un usuario por servicio. En la Tarea 6 pasan a Kubernetes y aparecen llamadas HTTP síncronas:

- el borde llama a **pedidos**;
- **pedidos** consulta a **facturación** (factura de un pedido) y a **rastreo** (seguimiento).

Dentro del clúster, sin malla, cualquier pod puede abrir una conexión en texto claro a cualquier Service. Es justo el modelo de «red interna de confianza» que NIST SP 800-207 pide abandonar: la ubicación en la red no debe conceder acceso.

Requisitos del enunciado y de la Tarea 1:
- mTLS en modo **estricto** para todos los servicios del proyecto;
- **políticas de autorización por identidad** que reflejen el diagrama C4;
- funcionar con el escalado por longitud de cola de la Tarea 7 (KEDA) sin trabajo adicional en la aplicación;
- equipo de 4 personas y presupuesto ≤ USD 700/mes.

## Opciones

| | A · **Istio 1.32 (sidecar)** | B · **Linkerd (edge)** | C · Sin malla: TLS en cada servicio + NetworkPolicy |
|---|---|---|---|
| mTLS estricto | `PeerAuthentication` `STRICT` por namespace o en toda la malla | `config.linkerd.io/default-inbound-policy: all-authenticated` | Cada servicio gestiona certificados y rotación; NetworkPolicy no autentica, solo filtra IP |
| Autorización por identidad | `AuthorizationPolicy` por principal SPIFFE, método y ruta, más claims del JWT | `Server` + `AuthorizationPolicy` + `MeshTLSAuthentication` (por identidad; reglas HTTP con `HTTPRoute`) | Código propio en cada servicio |
| Validación de JWT en la malla | Sí, nativa (`RequestAuthentication`: JWKS, iss, aud, exp) | No nativa (hace falta otro componente) | En cada servicio |
| Control de salida | `outboundTrafficPolicy: REGISTRY_ONLY`, `ServiceEntry` y `Sidecar` | Limitado | NetworkPolicy de salida |
| Costo de recursos | Mayor: ~50 MB por sidecar, istiod ~250 MB | Menor: proxy en Rust, ~10-20 MB | Ninguno adicional |
| Versiones estables | Abiertas (1.32, soportada hasta ~jun 2027) | Desde 2024 las versiones estables son de Buoyant; la comunidad usa *edge* | — |
| Esfuerzo para el equipo | Medio: más recursos de configuración | Bajo | Alto y repetido en 5 servicios |

## Decisión

Se adopta la **opción A: Istio 1.32 en modo sidecar, perfil `minimal` (solo istiod)**. Configuración en `k8s/cluster/istio.yaml` y `k8s/seguridad/`.

1. **mTLS `STRICT`** en toda la malla (`istio-system`) y explícitamente en `logiandes` y `borde`.
2. **Identidad = ServiceAccount**, una por servicio (`svc-pedidos`, `svc-orquestador`, `svc-rastreo`, `svc-facturacion`, `svc-notificaciones`) más `gateway` para el borde. Todas tienen `automountServiceAccountToken: false`: los servicios no usan la API de Kubernetes.
3. **Denegar por defecto** (`AuthorizationPolicy` vacía en `logiandes`) y permitir solo las aristas del C4:

| Origen (principal SPIFFE) | Destino | Operaciones permitidas |
|---|---|---|
| `ns/borde/sa/gateway` + JWT válido con rol de lectura | pedidos | `GET /pedidos`, `GET /pedidos/*` |
| `ns/borde/sa/gateway` + JWT válido con rol `cliente-corporativo` o `despachador` | pedidos | `POST /pedidos` |
| `ns/logiandes/sa/svc-pedidos` | facturación | `GET /facturas/*` |
| `ns/logiandes/sa/svc-pedidos` | rastreo | `GET /seguimiento/*` |
| (nadie) | orquestador, notificaciones | — (solo consumen de RabbitMQ) |

4. **Salida controlada.** Con `REGISTRY_ONLY` los sidecars solo alcanzan los destinos registrados: Services del clúster y dos `ServiceEntry`, uno para RabbitMQ (10.0.13.11-13:5671) y otro para HAProxy/PostgreSQL (10.0.11.10:5432). El `Sidecar` del borde limita además su salida a pedidos y Keycloak.
5. **El borde está en la malla**, con identidad propia, pero su puerto público 8443 no pasa por el sidecar (`excludeInboundPorts`): los clientes externos no tienen certificado de la malla y el TLS público lo termina Nginx.
6. **Bitácora de acceso en JSON** con `DOWNSTREAM_PEER_URI_SAN`: cada solicitud denegada queda registrada con la identidad que la intentó.

## Consecuencias

**Positivas** (medidas en `k8s/evidencias/paso4-pruebas-*`):
- Un pod sin sidecar que llama a facturación o a pedidos recibe `Connection reset by peer`, y el proxy registra `filter_chain_not_found`.
- notificaciones → facturación y notificaciones → pedidos: `403 RBAC: access denied`, con `identidad_origen = spiffe://cluster.local/ns/logiandes/sa/svc-notificaciones` en el registro.
- El JWT se valida en el sidecar del recurso (ADR-0007b), sin código en los servicios.
- KEDA (T7) escala Deployments: cada réplica nueva recibe su sidecar y su identidad sin cambios.

**Negativas y mitigaciones:**
- **Más recursos:** 7 sidecars con un límite de ≈ 48 MiB cada uno más istiod. En un nodo de 2 vCPU/8 GB de la T2 es aceptable. Si el costo fuera decisivo, el modo *ambient* de Istio quita los sidecars; se reevalúa en la T7.
- **Arranque:** el servicio podría conectarse antes de que su proxy esté listo. Se mitiga con `holdApplicationUntilProxyStarts: true`.
- **Las conexiones a RabbitMQ y PostgreSQL no usan el mTLS de la malla**, porque están fuera del clúster. Siguen protegidas por el TLS de la aplicación (AMQPS y `verify-full`) y por el `ServiceEntry`. Si se migraran al clúster con sus operadores (riesgo R-33), entrarían en la malla.
- **Keycloak queda fuera de la malla:** istiod, que no está en la malla, debe leer su JWKS. Se protege con HTTPS propio (CA del laboratorio, `jwksResolverExtraRootCA`) y `BLOCKED_CIDRS_IN_JWKS_URIS` contra SSRF.
- Las políticas por identidad no sustituyen a las de red: en producción se añaden NetworkPolicy (defensa en profundidad), que kindnet no aplica en el laboratorio.

## Cumplimiento

- `istioctl analyze -A`: sin problemas de validación.
- `k8s/pruebas/plan-seguridad.sh`, pruebas 6a/6b (sin certificado), 7a/7b (identidad no autorizada) y 7c (arista permitida).
