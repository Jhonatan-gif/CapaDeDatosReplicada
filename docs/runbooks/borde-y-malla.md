# Runbook · Borde (WAF), identidad y malla de servicios (Tarea 6)

Contexto: `kubectl --context kind-logiandes` en el laboratorio. En producción, el mismo procedimiento sobre k3s (enmienda T6 del ADR-0003).

## 1. Un usuario legítimo recibe 403 del WAF (falso positivo)

1. Ubicar la transacción con el `x-request-id` que devolvió el borde, o por hora:
   ```bash
   kubectl -n borde logs deploy/borde -c nginx --since=15m | docker run --rm -i logiandes/pruebas-seguridad:1.0 python resumen_waf.py --detalle
   ```
2. Identificar la **regla**, la **variable** (p. ej. `ARGS:json.observaciones`) y la **ruta**.
3. Agregar una exclusión acotada en `k8s/borde/exclusiones-antes-crs.conf`:
   - `ctl:ruleRemoveTargetById=<regla>;<variable>`;
   - dentro de una regla que filtre por método y ruta;
   - con un ID nuevo en el rango 100100-100199.

   **Nunca** desactivar una regla completa ni subir el umbral de anomalía.
4. Aplicar y repetir el tráfico legítimo y las pruebas de ataque:
   ```bash
   bash k8s/scripts/crear-secretos-k8s.sh && kubectl -n borde rollout restart deploy/borde
   kubectl -n borde logs deploy/borde -c nginx | grep "rules loaded"     # 873 del CRS + exclusiones
   docker run --rm --network kind ... python trafico_legitimo.py 60      # 0 alertas
   bash k8s/pruebas/plan-seguridad.sh                                    # 2a-3b siguen en 403
   ```

## 2. Cambiar el modo del WAF (emergencia)

Solo si el WAF bloquea una función crítica y no hay tiempo para una exclusión. Queda registrado y tiene un límite de tiempo.

```bash
kubectl -n borde create configmap waf-modo --from-literal=MODSEC_RULE_ENGINE=DetectionOnly --dry-run=client -o yaml | kubectl apply -f -
kubectl -n borde rollout restart deploy/borde
# ... corregir con una exclusión (sección 1) y volver a On antes de 24 h
```

## 3. Un servicio recibe 403 `RBAC: access denied` o conexiones reiniciadas

- Revisar el registro del sidecar destino, en particular los campos `detalle` e `identidad_origen`:
  ```bash
  kubectl -n logiandes logs deploy/<destino> -c istio-proxy --since=10m | grep -E '"codigo":(403|0)'
  ```
- `rbac_access_denied_matched_policy[none]`: la arista no está en `k8s/seguridad/autorizacion.yaml`. Si es una relación nueva del C4, se agrega **con su ADR o su actualización del C4**. Si no, es un intento de movimiento lateral y se escala como incidente.
- `filter_chain_not_found`: el origen no tiene sidecar. Revisar la etiqueta `istio-injection=enabled` del namespace y reiniciar el Deployment.
- `jwt_authn_access_denied{...}`: token inválido o caducado (sección 4).

## 4. Problemas con tokens

- Validar los claims sin exponer el token:
  ```bash
  python cliente_oidc.py claims <token>
  ```
  Deben verse `iss` y `aud`, el rol esperado y que `exp_en_s` sea positivo.
- `Jwt_verification_fails` tras una rotación de claves en Keycloak: istiod refresca el JWKS cada 20 min. Para forzarlo, `kubectl -n istio-system rollout restart deploy/istiod`. **Antes de retirar la clave vieja**, mantener ambas claves publicadas al menos 1 vida de token + 20 min.
- **Rotar el secreto de una integración** (p. ej. `integracion-farmasur`):
  1. Regenerar el secreto en Keycloak.
  2. Actualizar `k8s/.secretos/cliente_farmasur` y el `Secret` `keycloak-credenciales`.
  3. Entregar el secreto nuevo al cliente por un canal seguro.
  4. Los tokens emitidos con el secreto anterior siguen valiendo ≤ 5 min.
- **Cuenta bloqueada por fuerza bruta** (5 intentos fallidos, espera de hasta 15 min): consola de administración de Keycloak, que solo es accesible desde dentro del clúster:
  ```bash
  kubectl -n identidad port-forward svc/keycloak 8443
  ```

## 5. Ráfaga o abuso desde una IP

- Contar las respuestas por IP en el registro del borde:
  ```bash
  kubectl -n borde logs deploy/borde -c nginx --since=5m | grep '^{"ts"' | sed -E 's/.*"ip":"([^"]+)".*"estado":([0-9]+).*/\1 \2/' | sort | uniq -c | sort -rn | head
  ```
- Si una IP sostiene muchas 429, bloquearla en el grupo de seguridad o en el WAF de AWS. Si muchas IP lo hacen a la vez, es una DDoS distribuida (R-36): escalar a AWS Shield.

## 6. Reinicio del clúster o del equipo

Orden obligatorio:
1. PostgreSQL (T3) y RabbitMQ (T5).
2. Keycloak: `kubectl -n identidad get pods`, hasta `1/1`.
3. istiod.
4. Servicios y borde.

Si Keycloak no está listo, istiod no puede leer el JWKS y **toda** solicitud con token responde 401. Es un fallo seguro: nada entra sin validar.

**Ocurrió el 28-12-2026** al reiniciar Docker Desktop: el nodo y todos sus pods arrancaron a la vez, istiod intentó leer el JWKS antes de que Keycloak respondiera y la corrida 3 del plan dio 16/23 (evidencia en `k8s/evidencias/paso4-pruebas-20261227-231502/99-hallazgo-jwks-tras-reinicio.txt`). Istio no se recupera solo hasta el siguiente refresco del JWKS. Diagnóstico y corrección:

```bash
kubectl -n istio-system logs deploy/istiod --since=30m | grep "JWKS fetch failed"   # síntoma
kubectl -n identidad rollout status deploy/keycloak                                 # esperar a Keycloak
kubectl -n istio-system rollout restart deploy/istiod                               # volver a leer el JWKS
```

`k8s/scripts/levantar.sh` hace esta comprobación al final (paso 6).
