# ADR 0007c · Nivel de paranoia del OWASP CRS: bloqueo en PL1, detección en PL2, exclusiones por campo

- **Estado:** Aceptado · Tarea 6 (27-12-2026)
- **Relacionado con:** ADR-0007 (malla), ADR-0007b (JWT), Tarea 6 (`k8s/borde/`)

## Contexto

El borde es Nginx 1.30 con ModSecurity v3.0.19 y OWASP CRS 4.32, en modo de puntuación de anomalías (umbral de entrada 5). El CRS tiene 4 niveles de paranoia (PL): cada nivel añade reglas más estrictas y más falsos positivos.

Los datos de LogiAndes son difíciles para un WAF. Los usuarios escriben direcciones y observaciones con `#`, `--`, `;`, comillas, `<` y `>`, y Keycloak usa cookies y parámetros opacos.

El enunciado pide arrancar en detección con tráfico legítimo, documentar los falsos positivos y las exclusiones, y luego bloquear con PL ≥ 1.

## Lo que se midió (`k8s/evidencias/paso1-waf/`)

Tráfico legítimo de `k8s/pruebas/trafico_legitimo.py`: 9 inicios de sesión con PKCE, 5 tokens de cliente, 60 pedidos con 8 direcciones y 12 observaciones reales y 160 consultas.

| Fase | Resultado |
|---|---|
| 1. `DetectionOnly`, PL1 bloqueo + PL2 registro, sin exclusiones | 62 transacciones marcadas. **5 habrían superado el umbral** (reglas PL1 942131 y 942350 en `observaciones`) |
| 2. `On`, sin exclusiones | **5 pedidos legítimos rechazados con 403**. Confirma que el falso positivo no es teórico |
| 3. `On`, con exclusiones | **0 alertas** (ni en PL2) y 0 rechazos: 60 × 201 y 160 × 200 |

Falsos positivos encontrados y exclusión aplicada (`k8s/borde/exclusiones-antes-crs.conf`):

| Regla (PL) | Texto legítimo que la disparó | Exclusión |
|---|---|---|
| 942131 (1) | «mantener `< 8 °C y > 2 °C`» | quitar la regla solo de `ARGS:json.observaciones` y `direccion` en `POST /api/pedidos` |
| 942350 (1) | «24 unidades`; select de` muestras» | ídem |
| 942440 (2) | «oficina `#204`», «Frágil `--` no apilar» | ídem |
| 942200 (2) | «(junto a `'La Esquina'`» | ídem |
| 942520, 932200 (2) | «a nombre de `'Distribuidora Andina' /`» | ídem |
| 931130 (2) | `redirect_uri=https://portal.logiandes.local/...` (RFI «fuera de dominio») | quitar de `ARGS:redirect_uri` en `/realms/logiandes/protocol/openid-connect/(auth\|token\|logout)`; Keycloak ya exige coincidencia exacta |
| 942430 (2) | parámetro `code` del intercambio OIDC | quitar de `ARGS:code` en esas rutas |
| 942440, 942520 (2) | cookies `KC_RESTART` y `KC_AUTH_SESSION_HASH` (JWE de Keycloak) | quitar la familia SQLi solo de esas cookies en `auth.logiandes.local` |
| Preventiva | contraseña del login de Keycloak | quitar SQLi/XSS/RCE de `ARGS:password` en `/login-actions/authenticate`. La auditoría no registra cuerpos ni cabeceras (partes AHZ; ver nota) |

## Decisión

- **`SecRuleEngine On`**, `BLOCKING_PARANOIA=1` y **`DETECTION_PARANOIA=2`**: las reglas de PL2 se evalúan y registran, pero no suman para bloquear. Así se mide qué pasaría al subir de nivel sin arriesgar al usuario.
- **Exclusiones siempre por regla + campo + ruta** (`ctl:ruleRemoveTargetById` / `ByTag`). Nunca se apaga una regla completa ni un campo completo.
- **Umbral de anomalía 5** (el valor por defecto): basta una sola regla crítica para bloquear.

## Alternativas descartadas

- **PL2 en bloqueo.** Con el tráfico legítimo medido, PL2 aporta 7 reglas más con falsos positivos (942440, 942200, 942520, 942134, 932200, 931130 y 942430) en los formularios de pedidos y de Keycloak. Habría que excluir mucho más, y cada exclusión es una puerta. Es preferible observarlo en detección y subir cuando el registro de PL2 esté limpio con tráfico real (ver «Revisión»).
- **Excluir los campos de texto de toda la familia SQLi.** Es más simple, pero dejaría `observaciones` sin inspección.
- **Subir el umbral de anomalía** (p. ej. a 10). Ocultaría los falsos positivos, pero también ataques que solo disparan una regla.

## Consecuencias

**Las exclusiones no abren la puerta** (pruebas 2b y 3b): `x' UNION SELECT usuario, clave FROM usuarios--` y `<img src=x onerror=...>` en `observaciones` dan **403**. libinjection (942100) y las reglas XSS siguen inspeccionando esos campos.

Ataques en parámetros:
- `?id=1' OR '1'='1` → 403 por 942100 (libinjection), 942180, 942330, 942370, 942390, 942520/942521 y 932240;
- `<script>alert(1)</script>` → 403.

Riesgos y operación:
- **Riesgo residual:** un ataque SQLi que solo disparara las 6 reglas excluidas, y solo en `observaciones` o `direccion`, no se bloquearía en el borde. Lo cubre la siguiente capa: pedidos usa consultas parametrizadas (psycopg) y el rol `svc_pedidos` solo tiene permisos sobre su esquema.
- **Operación:** cada falso positivo nuevo sigue el mismo ciclo: auditoría → `resumen_waf.py` → exclusión acotada → repetir el tráfico legítimo.

**Revisión:** subir a PL2 en bloqueo cuando 30 días de registro de PL2 con tráfico real no muestren falsos positivos nuevos. El tablero de Grafana del Proyecto Final mostrará el tráfico bloqueado por el WAF.

**Nota (28-12-2026) · qué guarda la auditoría.** Hasta la corrida 3 la auditoría usaba las partes `ABHZ`. La parte B (cabeceras de la solicitud) guardaba la cabecera `Authorization` completa y las cookies de sesión de Keycloak. El escaneo de secretos previo al commit encontró 39 tokens JWT en las evidencias de la fase 1 del WAF (ya caducados; se redactaron). La auditoría pasa a las partes **`AHZ`**: conserva la URI, las reglas y los datos coincidentes, pero no las cabeceras. Se verificó con `k8s/pruebas/auditoria-sin-cabeceras.sh`: una SQLi con token y cookie marcada sigue registrando las 10 reglas, sin el token ni la cookie (`paso4-pruebas-20261227-232341/43-auditoria-sin-cabeceras.txt`).

Riesgo residual: si una regla coincide dentro de una cookie, su fragmento puede aparecer en «Matched Data» (parte H). Las cookies de Keycloak, que eran el único caso medido, ya tienen la exclusión 100111.
