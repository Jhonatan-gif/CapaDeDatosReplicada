# Modelo de amenazas STRIDE de LogiAndes · Tarea 6

Se aplica STRIDE sobre el diagrama C4 de contenedores actualizado en la Tarea 5 (Figura 3 del informe de la Tarea 6). STRIDE significa:
- **S**uplantación;
- manipulación (**T**ampering);
- **R**epudio;
- divulgación de **I**nformación;
- denegación de servicio (**D**oS);
- **E**levación de privilegios.

Los elementos analizados son:
- cliente/portal;
- borde;
- Keycloak;
- API de pedidos;
- orquestador, rastreo, facturación y notificaciones;
- RabbitMQ;
- PostgreSQL;
- almacenamiento (T4);
- plano de control de Kubernetes e Istio.

Hay dos fronteras de confianza:
- **F1 Internet → borde:** la única entrada pública (`api.` y `auth.logiandes.local`, 443).
- **F2 clúster → dependencias de datos:** RabbitMQ y PostgreSQL fuera del clúster, alcanzables solo por las IP declaradas.

## 1. Modelo inicial (antes de la Tarea 6)

Es el estado al cerrar la Tarea 5: servicios en contenedores sin malla, la API de pedidos publicada directamente en `127.0.0.1:8080` sin autenticación y la red interna considerada de confianza.

| ID | STRIDE | Elemento | Amenaza | Control existente | Riesgo |
|---|---|---|---|---|---|
| A1 | S | API de pedidos | Cualquiera que alcance la API crea pedidos a nombre de un cliente | Ninguno (sin autenticación) | **Alto** |
| A2 | E | API de pedidos | No hay roles: un usuario de solo lectura podría escribir | Ninguno | **Alto** |
| A3 | T | API de pedidos | Inyección SQL o XSS en `observaciones` o `direccion` | Consultas parametrizadas (psycopg) | Medio |
| A4 | D | API de pedidos | Ráfaga desde una IP agota el pool de la base de datos y degrada a todos | Ninguno | **Alto** |
| A5 | S | Servicio → servicio | Un proceso del clúster se hace pasar por pedidos y consulta facturación | Ninguno (texto claro, sin identidad) | **Alto** |
| A6 | I | Tráfico interno HTTP | Escucha en la red del clúster | Ninguno | Medio |
| A7 | E | Pod comprometido | Movimiento lateral a cualquier servicio interno | Ninguno | **Alto** |
| A8 | S | RabbitMQ | Publicar eventos falsos (p. ej. `FacturaEmitida`) | Usuario por servicio y permisos de tópico (T5) | Bajo |
| A9 | T | Mensajes | Alterar un mensaje en tránsito | AMQPS TLS 1.3 (T5) | Bajo |
| A10 | I | PostgreSQL | Lectura del esquema de otro servicio | Un rol y un esquema por servicio, TLS verify-full (T3/T5) | Bajo |
| A11 | R | Todas | No poder atribuir quién creó o consultó un pedido | Registro de la aplicación sin identidad | Medio |
| A12 | S/E | Identidad | No existe proveedor de identidad: no hay usuarios ni flujos | — | **Alto** |
| A13 | I | Secretos | Contraseñas en variables visibles o en Git | Docker secrets y `.gitignore` (T4/T5) | Bajo |
| A14 | T | Salida de los servicios | Exfiltración hacia cualquier destino de Internet | Ninguno | Medio |

## 2. Modelo actualizado: control, prueba y riesgo residual

La evidencia está en `k8s/evidencias/paso1-waf/` (P1) y `k8s/evidencias/paso4-pruebas-*` (prueba Nx del plan).

| ID | STRIDE | Amenaza | Control implementado (T6) | Prueba que lo evidencia | Riesgo residual aceptado |
|---|---|---|---|---|---|
| A1 | S | Crear pedidos sin identidad | JWT de Keycloak obligatorio: el borde corta la falta de `Bearer` y el sidecar valida firma (JWKS), iss, aud y exp | 4a 401 · 4b firma alterada 401 · 4c `alg=none` 401 · 4e caducado 401 | **Bajo.** Tolerancia de reloj de 60 s tras `exp` (4d: se acepta a +18 s y +26 s). Ventana de un token robado ≤ 6 min |
| A2 | E | Escribir con un rol de lectura | `AuthorizationPolicy`: POST solo para `cliente-corporativo` y `despachador` | 5a auditor POST 403 · 5b auditor GET 200 · 5c despachador POST 201 | **Bajo.** Un `cliente-corporativo` puede consultar pedidos de otro cliente si conoce el UUID (sin autorización por objeto). Pendiente para el PF: filtrar por `azp`/cliente |
| A3 | T | SQLi y XSS | WAF CRS 4.32 en bloqueo (PL1, umbral 5), exclusiones solo por regla, campo y ruta, y consultas parametrizadas | 2a/2b SQLi 403 (942100 libinjection y otras) · 3a/3b XSS 403 · P1: 0 falsos positivos con tráfico legítimo | **Bajo.** Las 6 reglas excluidas en `observaciones`/`direccion` (ADR-0007c) quedan cubiertas por la parametrización |
| A4 | D | Ráfaga desde una IP | `limit_req` 20 r/s + ráfaga 40 por IP (429); 5 r/s en Keycloak; `limit_conn` 50 | 9a: 200/s × 30 s → 613-640 × 200 y 5 269-5 360 × 429 (corrida final: 640 × 200, exactamente tasa + ráfaga) · 9b: otra IP, 100 % 200 · 9c: 0 reinicios | **Medio.** Una DDoS distribuida (muchas IP) no se frena por IP. En producción: AWS Shield/WAF delante. La latencia del cliente legítimo sube en el equipo compartido (p95 53-486 ms) |
| A5 | S | Suplantar un servicio interno | mTLS `STRICT` con identidad SPIFFE por ServiceAccount | 6a/6b: pod sin malla → `Connection reset` (`filter_chain_not_found`) | **Bajo.** Quien obtenga el token de una ServiceAccount con permiso para crear pods podría lanzar un pod con esa identidad: RBAC de Kubernetes restringido (`automountServiceAccountToken: false`) |
| A6 | I | Escucha en la red interna | mTLS en todo el tráfico de la malla; TLS de aplicación hacia RabbitMQ y PostgreSQL | 6a (sin TLS no hay conexión) · `istioctl analyze` | **Bajo** |
| A7 | E | Movimiento lateral | Denegar por defecto y permitir por identidad solo las aristas del C4 | 7a notificaciones → facturación 403 · 7b notificaciones → pedidos 403 · 7c pedidos → facturación 200 · `rbac.denied` 0 → 1 | **Bajo.** Un pod de pedidos comprometido puede leer facturas y seguimiento, que es su arista legítima |
| A8 | S | Eventos falsos en RabbitMQ | Sin cambios (T5): usuario por servicio y permisos de tópico | T5: 19/19 permisos | Bajo |
| A9 | T | Alterar mensajes | AMQPS (T5) | T5 | Bajo |
| A10 | I | Datos de otro servicio | Sin cambios (T3/T5); Keycloak con base y rol propios y regla `pg_hba` solo desde HAProxy | `pg_hba_file_rules` línea 11 | Bajo |
| A11 | R | No atribuir acciones | `creado_por` desde el JWT validado; bitácora del borde (IP, id de solicitud) y del proxy (identidad SPIFFE, código, detalle) con el mismo `x-request-id` | 4b/5a/7a: registros del sidecar con `identidad_origen` y `detalle` | **Medio.** Sin trazas distribuidas ni retención central (R-31) |
| A12 | S/E | Sin IdP | Keycloak 26.4: realm `logiandes`, PKCE S256 para el portal, credenciales de cliente para integraciones, `sslRequired=all`, protección contra fuerza bruta (5 fallos), contraseña ≥ 12 | Tokens con claims correctos (`01-tokens-claims.txt`) · 8a/8b consola y realm maestro 403 desde fuera | **Medio.** Keycloak tiene una sola réplica (riesgo R-35); si istiod arranca antes que Keycloak, rechaza todos los JWT hasta reiniciarlo (R-40, corrida 3) |
| A13 | I | Secretos expuestos | Kubernetes `Secret` creados desde archivos ignorados por Git; el secreto de los clientes se inyecta al importar el realm; la auditoría del WAF no guarda cuerpos ni cabeceras (partes AHZ: sin contraseñas, tokens ni cookies) | Revisión de secretos antes del commit (encontró tokens en la auditoría: corregido) · `43-auditoria-sin-cabeceras.txt` 3/3 | **Medio.** Los `Secret` de Kubernetes van en base64 en etcd sin cifrado KMS en el laboratorio (en producción: cifrado de etcd con KMS, ver T4) |
| A14 | T/I | Exfiltración | `outboundTrafficPolicy: REGISTRY_ONLY` y `ServiceEntry` solo para RabbitMQ y PostgreSQL; `Sidecar` del borde limitado a pedidos y Keycloak | Los servicios solo llegan a 10.0.13.11-13:5671 y 10.0.11.10:5432 | Bajo |
| A15 | I | Fuga de detalles internos en las respuestas | El borde oculta `WWW-Authenticate` con la URL interna y `x-envoy-upstream-service-time`; `Server: logiandes-borde` | `cabeceras-borde.sh`: 7/7 en `paso4-pruebas-20261227-232341/42-correccion-cabeceras-internas.txt` (hallazgo del plan, corregido) | Bajo |
| A16 | D/T | SSRF del resolvedor de JWKS | `BLOCKED_CIDRS_IN_JWKS_URIS` (169.254/16, 127/8); JWKS por HTTPS verificado | `istioctl analyze` sin el aviso IST0175 | Bajo |
| A17 | S | Clientes TLS antiguos y nombres ajenos | TLS 1.2/1.3; `ssl_reject_handshake` para SNI no publicados; HSTS | Prueba 1: TLS 1.3, TLS 1.1 rechazado, SNI ajeno rechazado | Bajo |

## 3. Riesgos residuales que se trasladan

Pasan a la revisión Well-Architected (`docs/resultados-tarea6.md`):

- **R-34.** Autorización por objeto: un cliente corporativo puede leer pedidos ajenos si conoce el UUID.
- **R-35.** Keycloak con una sola réplica: si se cae, no se emiten tokens nuevos; los emitidos siguen valiendo hasta 5 min.
- **R-36.** DDoS distribuida: el límite por IP no basta.
- **R-37.** `Secret` de Kubernetes sin cifrado KMS en etcd.
- **R-38.** Tolerancia de reloj de 60 s en la validación del JWT.
- **R-40.** Arranque en frío: si istiod lee el JWKS antes de que Keycloak responda, rechaza todos los JWT hasta reiniciarlo (falla segura; `levantar.sh` lo detecta).
