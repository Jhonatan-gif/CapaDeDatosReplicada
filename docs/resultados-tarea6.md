# Resultados de la Tarea 6 · Borde seguro y comunicación Zero Trust

Todo se midió en el laboratorio de este equipo (8 CPU compartidas con otros 4 clústeres kind ajenos al proyecto). Componentes:

- **Clúster kind `logiandes`:** Kubernetes 1.37, un nodo.
- **Malla:** Istio 1.32.2.
- **Borde:** Nginx 1.30.9 con ModSecurity 3.0.19 y OWASP CRS 4.32.0.
- **Identidad:** Keycloak 26.4.7.
- **Dependencias:** los servicios de la Tarea 5 contra el PostgreSQL de la T3 y el RabbitMQ de la T5.

Las cifras salen de `k8s/evidencias/`.

## Requisitos frente a evidencias

| Requisito | Evidencia | Archivo |
|---|---|---|
| Servicios de la T5 en Kubernetes, una ServiceAccount por servicio | 5 Deployments (orquestador × 2) + borde, todos `2/2` con sidecar; 6 ServiceAccount (`svc-*`, `gateway`) sin token de la API montado | `k8s/base/servicios.yaml`, `k8s/borde/borde.yaml` |
| Modelo de amenazas STRIDE inicial | 14 amenazas sobre el C4 de la T5, con su riesgo | `docs/modelo-amenazas-stride.md` §1 |
| Paso 1 · WAF en detección y luego en bloqueo, falsos positivos y exclusiones | 3 fases con el mismo tráfico legítimo: 62 alertas (5 sobre el umbral) → 5 pedidos legítimos con 403 → 0 alertas con 4 reglas de exclusión acotadas | `k8s/evidencias/paso1-waf/`, `k8s/borde/exclusiones-antes-crs.conf` |
| Paso 1 · Limitación de tasa por IP con 429 y TLS en el borde | 20 r/s + ráfaga 40 (API), 5 r/s + 20 (identidad); TLS 1.2/1.3, HSTS, SNI ajeno rechazado | `k8s/borde/nginx-borde.conf.template`, prueba 1 y 9 |
| Paso 2 · Malla con mTLS estricto y autorización por identidad | `PeerAuthentication` STRICT (malla, `logiandes`, `borde`); denegar por defecto y 4 reglas ALLOW según el C4; salida `REGISTRY_ONLY` | `k8s/seguridad/`, ADR-0007 |
| Paso 3 · Keycloak con base persistente, realm, clientes y roles | Base `keycloak` y rol propio en el PostgreSQL de la T3 (TLS verify-full). Realm `logiandes`: `portal-logiandes` (público, código + PKCE S256), `integracion-farmasur` e `integracion-auditoria` (confidenciales, credenciales de cliente), roles `cliente-corporativo`, `despachador` y `auditor` | `k8s/identidad/` |
| Paso 3 · Protección de la API con JWT (firma, iss, aud, exp, rol) | `RequestAuthentication` + `AuthorizationPolicy` en el sidecar de pedidos; el borde corta la falta de token con 401 | `k8s/seguridad/jwt.yaml`, ADR-0007b |
| Paso 4 · Plan de pruebas | **23/23 casos** como se esperaba (corrida 4, la final) | `k8s/evidencias/paso4-pruebas-20261227-232341/00-resumen.txt` |
| Paso 5 · STRIDE actualizado, ADR y Well-Architected | 17 amenazas con control, prueba y riesgo residual; ADR 0007, 0007b, 0007c y enmienda T6 del ADR-0003 | `docs/modelo-amenazas-stride.md`, `docs/adr/` |

## Paso 1 · Ajuste del WAF con tráfico legítimo

Tráfico de `k8s/pruebas/trafico_legitimo.py`, el mismo en las tres fases:
- 9 inicios de sesión con PKCE;
- 5 tokens de cliente;
- 60 pedidos con direcciones y observaciones reales;
- 160 consultas.

| Fase | Configuración | Resultado |
|---|---|---|
| 1 | `DetectionOnly`, PL1 bloqueo + PL2 registro, sin exclusiones | 62 transacciones con alertas; **5 sobre el umbral** (942131 y 942350, PL1, en `observaciones`); 0 rechazos |
| 2 | `On`, sin exclusiones | **5 × 403 a pedidos legítimos** (60 → 55 × 201) |
| 3 | `On`, con exclusiones | **0 alertas** (ni en PL2) · 60 × 201 · 160 × 200 · 9 logins y 5 tokens correctos |

**Hallazgo de la fase 2.** La imagen `owasp/modsecurity-crs:nginx` actual ya no carga `/opt/modsecurity/rules/before-crs/`. Las exclusiones se habían montado ahí y no tenían efecto (seguían cargadas 873 reglas). Se montaron como `REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf`, el nombre estándar del CRS, y pasaron a cargarse 877 reglas. Sin repetir el tráfico legítimo en modo bloqueo, el error habría llegado a producción.

## Paso 4 · Plan de pruebas (corrida 4, final)

Se hicieron cuatro corridas completas de `k8s/pruebas/plan-seguridad.sh`; todas sus carpetas están en `k8s/evidencias/`. La 1 encontró la tolerancia de reloj y un error de comparación del propio script; la 2 dio 23/23; la 3, hecha justo después de reiniciar Docker Desktop, dio 16/23 por el hallazgo 6; la 4, con el equipo ya estable, dio **23/23** y es la que se entrega.

| # | Prueba | Esperado | Obtenido | Control que actuó |
|---|---|---|---|---|
| 1 | TLS del borde | TLS 1.3, TLS ≤ 1.1 y SNI ajeno rechazados | Correcto | Nginx (`ssl_protocols`, `ssl_reject_handshake`) |
| 2a | SQLi `?id=1' OR '1'='1` | 403 | 403 | CRS: 942100 (libinjection), 942180, 942330, 942370, 942390, 942520/521, 932240 → 949110 |
| 2b | SQLi `UNION SELECT … --` en `observaciones` (campo con exclusiones) | 403 | 403 | CRS (las exclusiones no abren la puerta) |
| 3a | XSS `<script>alert(1)</script>` en `?id=` | 403 | 403 | CRS 941xxx |
| 3b | XSS `<img onerror=…>` en `observaciones` | 403 | 403 | CRS 941xxx |
| 4a | Sin token | 401 | 401 | Borde |
| 4b | JWT con firma alterada | 401 | 401 | Sidecar: `Jwt_verification_fails` |
| 4c | JWT forjado `alg=none` con rol despachador | 401 | 401 | Sidecar (sin firma, rechazado) |
| 4d | JWT caducado hace 18 s | 200 (tolerancia) | 200 | — (ver hallazgo) |
| 4e | JWT caducado hace 81 s | 401 | 401 | Sidecar: `Jwt_is_expired` |
| 5a | Token de `auditor1` en POST | 403 | 403 | Sidecar: `rbac_access_denied_matched_policy[none]` |
| 5b/5c | Auditor en GET · despachador en POST (controles) | 200 · 201 | 200 · 201 | — |
| 6a/6b | Pod sin malla → facturación / pedidos | Rechazada | `Connection reset by peer` (curl 56) | Sidecar: `filter_chain_not_found` (mTLS STRICT) |
| 7a | notificaciones → facturación | 403 | 403 `RBAC: access denied` | Sidecar de facturación; `identidad_origen = …/sa/svc-notificaciones`; `rbac.denied` 0 → 1 |
| 7b | notificaciones → pedidos (directo) | 403 | 403 | Sidecar de pedidos (solo el principal del borde) |
| 7c | pedidos → facturación (control) | 200 | 200 | — |
| 8a/8b | Consola de admin y realm `master` de Keycloak desde fuera | 403 | 403 | Borde |
| 9a | Ráfaga k6 200/s × 30 s desde una IP | 429 tras tasa + ráfaga | 6 000 solicitudes: **640 × 200 y 5 360 × 429**, 0 errores de red | Nginx `limit_req` (`excess: 40.740 by zone "api_por_ip"`) |
| 9b | Cliente legítimo desde otra IP durante la ráfaga | Sin 429 | 68/68 × 200 (p95 53 ms) | Límite por IP (no global) |
| 9c | Estabilidad | 0 reinicios | 0 reinicios en los 7 pods | — |

**Ráfaga en las cuatro corridas.** Lo calculado es 20 r/s × 30 s + ráfaga de 40 = **640** respuestas 200. La corrida 4, con el equipo sin otra carga, dio exactamente 640.

| | Corrida 1 | Corrida 2 | Corrida 4 (final) |
|---|---|---|---|
| Solicitudes del atacante (tasa real) | 5 959 (198,4/s) | 5 882 (195,9/s) | 6 000 (200/s) |
| 200 / 429 | 634 / 5 325 | 613 / 5 269 | **640 / 5 360** |
| p95 de las respuestas 429 | 8,8 ms | 211 ms | 1,4 ms |
| p95 de las respuestas 200 | 404 ms | 2 064 ms | 51,6 ms |
| Cliente legítimo (otra IP): 200 / p95 | 68/68 · 98 ms | 61/61 · 486 ms | 68/68 · 53 ms |

(La corrida 3 no se compara: falló antes por el hallazgo 6.) La diferencia entre corridas viene del equipo, que es compartido con otros clústeres: en las corridas 1 y 2 estaba saturado. Las 429 se responden en el borde sin tocar la aplicación; las 200 incluyen la lectura en PostgreSQL. **El límite protege la disponibilidad, no la latencia:** con 20 r/s admitidas por IP, una sola IP todavía puede ocupar una parte del cómputo. En producción el límite se acompaña de cuotas por cliente (`azp`) y de un WAF/Shield delante del NLB (R-36).

## Hallazgos y correcciones

1. **Exclusiones sin efecto** por la ruta de montaje (Paso 1). Corregido; ver arriba.
2. **Tolerancia de reloj de 60 s en el JWT.** Corrida 1: un token caducado hace 24 s respondió 200. Se midió la frontera en las corridas 2 y 4: se acepta a +26 s y +18 s y se rechaza a +95 s y +81 s. Es el `clock_skew_seconds` por defecto de Envoy. Se acepta y documenta (ADR-0007b, R-38).
3. **Fuga de información en las respuestas 401.** El sidecar devolvía `WWW-Authenticate` con la URL interna (`https://pedidos.logiandes.svc.cluster.local/...`) y `x-envoy-upstream-service-time`. El borde ahora oculta ambas y responde `Bearer realm="logiandes", error="invalid_token"` (`k8s/pruebas/cabeceras-borde.sh`, 7/7 comprobaciones en `paso4-pruebas-20261227-232341/42-correccion-cabeceras-internas.txt`).

   Al corregirlo apareció un efecto lateral: un `add_header` dentro de una location anula la herencia de HSTS y de las demás cabeceras del server. Pasaba en `/api/` y también en las respuestas 401/403/429 que genera el propio borde (`@e401`, `@e403`, `@e429`), que salían sin HSTS. Ahora todas repiten las cabeceras.
4. **Realm sin scopes por defecto.** Definir `clientScopes` en el JSON del realm hace que Keycloak no cree `roles`, `basic` ni `profile`, y los tokens salían sin roles. El mapper de audiencia se movió a cada cliente y se reimportó el realm.
5. **Imágenes multiplataforma** que `kind load` no carga, y Docker Hub inaccesible desde el nodo. Se cargan con `docker save --platform linux/amd64` + `kind load image-archive`.
6. **Sobrecarga del equipo y JWKS vacío tras el reinicio.** Tras una suspensión del equipo, la carga del nodo superó 300. Las sondas `liveness` con 1 s de tiempo límite reiniciaron Keycloak y tres servicios que no estaban caídos; se subió el límite a 5 s y el umbral a 6 fallos. Después containerd quedó bloqueado dentro del nodo y hubo que reiniciar Docker Desktop. Al volver, istiod leyó el JWKS antes de que Keycloak respondiera, se quedó con un JWKS sin claves válidas y **rechazó todos los JWT** (corrida 3: 16/23). Es una falla segura, pero deja la API sin servicio hasta el siguiente refresco. Se corrigió reiniciando istiod y `levantar.sh` ahora lo detecta y lo hace solo (`99-hallazgo-jwks-tras-reinicio.txt`, runbook §6).
7. **Tokens y cookies en la auditoría del WAF.** El escaneo de secretos previo al commit encontró 39 tokens JWT (caducados) y cookies de sesión de Keycloak en los registros de la fase 1. Venían de la parte B (cabeceras) de la auditoría de ModSecurity. Se redactaron en las evidencias y la auditoría pasó a las partes `AHZ`: conserva la URI y las reglas, pero no las cabeceras. Lo verifica `k8s/pruebas/auditoria-sin-cabeceras.sh` (3/3, `43-auditoria-sin-cabeceras.txt`); ver la nota en ADR-0007c.

## Actualización de la revisión Well-Architected · pilar de seguridad

| ID | Riesgo previo | Estado tras la T6 | Comentario |
|---|---|---|---|
| SEC-1 Identidad | Sin proveedor de identidad; API sin autenticación | **Mitigado** | Keycloak OIDC; JWT validado en la malla (4a-4e) |
| SEC-2 Detección | Sin registro de denegaciones | **Mitigado parcialmente** | Auditoría JSON del WAF y bitácora de Istio con identidad SPIFFE; falta centralizarlas (PF/Grafana) |
| SEC-3 Protección de la infraestructura | Red interna de confianza | **Mitigado** | mTLS STRICT, denegar por defecto, salida `REGISTRY_ONLY` (6, 7) |
| SEC-4 Protección de datos en tránsito | TLS solo hacia RabbitMQ y PostgreSQL | **Mitigado** | TLS 1.2/1.3 en el borde, mTLS dentro, TLS de aplicación fuera |
| SEC-5 Respuesta a incidentes | — | Abierto → PF | Runbook del borde y la malla (`docs/runbooks/borde-y-malla.md`) |
| R-20 | HAProxy único (HRI) | Abierto → T7 | Keycloak también depende de él |
| R-31 | Sin trazas distribuidas | Abierto → T7 | El `x-request-id` ya correlaciona el borde con el proxy |

Riesgos nuevos:

| ID | Pilar | Hallazgo | Severidad | Acción | Tarea |
|---|---|---|---|---|---|
| R-34 | Seguridad | Sin autorización por objeto: un `cliente-corporativo` lee pedidos de otro cliente si conoce el UUID | MRI | Asociar el cliente al `azp`/grupo en Keycloak y filtrar en pedidos | PF |
| R-35 | Fiabilidad | Keycloak con una réplica: sin él no hay tokens nuevos | MRI | 2 réplicas (caché distribuida por JDBC_PING ya activa) y PodDisruptionBudget | T7 |
| R-36 | Seguridad | El límite por IP no frena una DDoS distribuida | MRI | AWS Shield Standard + WAF gestionado delante del NLB; cuotas por cliente | PF |
| R-37 | Seguridad | `Secret` de Kubernetes sin cifrado KMS en etcd | MRI | Cifrado de etcd con KMS (Vault/KES de la T4) o External Secrets | T7 |
| R-38 | Seguridad | Tolerancia de 60 s en la caducidad del JWT | LRI | Aceptado; reducir con `EnvoyFilter` si una auditoría lo exige | — |
| R-39 | Excelencia operativa | Las exclusiones del CRS deben revisarse con tráfico real | LRI | Revisión mensual del registro de PL2; subir a PL2 en bloqueo si está limpio 30 días (ADR-0007c) | PF |
| R-40 | Fiabilidad | Si istiod arranca antes que Keycloak, se queda con un JWKS sin claves y rechaza todos los JWT hasta el siguiente refresco | LRI | Comprobación automática en `levantar.sh`; en producción, Keycloak con 2 réplicas (R-35) y alerta sobre "JWKS fetch failed" | T7 |
