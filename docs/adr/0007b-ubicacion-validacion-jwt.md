# ADR 0007b · Dónde se valida el JWT: en el sidecar del servicio (Istio), con un corte previo en el borde

- **Estado:** Aceptado · Tarea 6 (27-12-2026)
- **Relacionado con:** ADR-0007 (malla de servicios), Tarea 6 (`k8s/seguridad/jwt.yaml`, `k8s/seguridad/autorizacion.yaml`, `k8s/identidad/`)

## Contexto

Keycloak (realm `logiandes`) emite tokens RS256 de 5 minutos con:
- `iss` = `https://auth.logiandes.local/realms/logiandes`;
- `aud` = `api-logiandes`, agregada por un mapper de audiencia en cada cliente;
- roles en `realm_access.roles`: `cliente-corporativo`, `despachador` y `auditor`.

El enunciado pide verificar firma (JWKS), emisor, audiencia, caducidad y rol, y justificar dónde se hace. El borde elegido es Nginx con ModSecurity, cuya versión abierta no valida JWT sin módulos adicionales (njs, Lua) o un `oauth2-proxy` delante.

## Opciones

| | A · **Sidecar de Istio del servicio** (`RequestAuthentication` + `AuthorizationPolicy`) | B · Borde (oauth2-proxy o un gateway como Kong/APISIX) | C · Código en cada servicio (PyJWT) |
|---|---|---|---|
| Qué valida | Firma con el JWKS (rotación automática), iss, aud, exp/nbf; roles y método/ruta en la política | Igual, con complementos | Igual, si cada equipo lo programa bien |
| Confianza en la red | Ninguna: se valida junto al recurso, aunque la solicitud venga de dentro del clúster | El servicio confía en que «si llegó, el borde lo validó»: cualquiera que se salte el borde entra | Ninguna |
| Componentes nuevos | Ninguno (la malla ya existe, ADR-0007) | Uno más en la ruta crítica | Ninguno, pero código repetido |
| Coherencia | Una sola configuración declarativa para todas las API | Una configuración | 5 implementaciones que se desincronizan |
| Respuesta sin token | 403 (Istio no distingue «sin token»), salvo que el borde lo corte antes | 401 | 401 |

## Decisión

Se adopta la **opción A** con un complemento mínimo en el borde:

1. **Sidecar de pedidos.** `RequestAuthentication` valida la firma con el JWKS de Keycloak (que istiod lee por HTTPS con la CA del laboratorio), `iss` y `aud = api-logiandes`, además de `exp` y `nbf`. El token no se reenvía al servicio (`forwardOriginalToken: false`). El sidecar entrega al servicio las cabeceras `x-jwt-usuario` y `x-jwt-cliente` ya validadas; con ellas pedidos registra `creado_por`.
2. **`AuthorizationPolicy`.** Exige un `requestPrincipal` del emisor, la audiencia y el rol según la operación: lectura para los tres roles y escritura solo para `cliente-corporativo` y `despachador`. Además, exige que el origen sea el principal del borde.
3. **Borde.**
   - Solo comprueba que exista una cabecera `Authorization: Bearer <token>` con forma válida. Si falta, responde **401** con `WWW-Authenticate`, que es lo que espera un cliente OAuth; el sidecar respondería 403.
   - Borra cualquier `x-jwt-*` que llegue desde fuera.
   - Oculta las cabeceras internas de la malla.
4. **Flujos por cliente** en Keycloak:
   - el portal, `portal-logiandes` (público), usa **código de autorización + PKCE S256** y no permite el flujo implícito ni el de contraseña;
   - las integraciones, `integracion-farmasur` e `integracion-auditoria` (confidenciales), usan **credenciales de cliente**, con el rol asignado a su cuenta de servicio.

## Consecuencias

**Positivas** (prueba 4 del plan, `k8s/evidencias/paso4-pruebas-*`):

| Caso | Respuesta | Quién la da |
|---|---|---|
| Sin token | 401 | Borde |
| Firma alterada | 401 `Jwt_verification_fails` | Sidecar de pedidos |
| Token `alg=none` forjado | 401 | Sidecar de pedidos |
| Token caducado más de 60 s | 401 `Jwt_is_expired` | Sidecar de pedidos |
| Auditor que intenta escribir | 403 `rbac_access_denied` | Sidecar de pedidos |
| notificaciones con un token válido pero llamando directo a pedidos | 403 | Sidecar de pedidos (el principal no es el borde) |

**Negativas y riesgos aceptados:**
- **Tolerancia de reloj de 60 s.** Envoy (`jwt_authn`) acepta tokens hasta 60 s después de `exp`; se midió que se aceptan a +18 s y +26 s y se rechazan a +81 s y +95 s (corridas 4 y 2). La exposición máxima de un token robado es de 5 min de vida + 60 s. Se acepta, porque protege contra desfases de reloj entre Keycloak y los nodos. Si hiciera falta reducirla, se acorta la vida del token o se ajusta `clock_skew_seconds` con un `EnvoyFilter`.
- **Sin revocación inmediata:** el JWT es autocontenido. Un token de una cuenta deshabilitada sigue valiendo hasta que caduca (≤ 6 min). Se mitiga con la vida corta y `revokeRefreshToken`.
- El 401 depende de que el tráfico pase por el borde. Dentro de la malla, la ausencia de token da 403, que igual es una denegación.
