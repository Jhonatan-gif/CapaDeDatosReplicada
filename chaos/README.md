# Experimentos de resiliencia (Proyecto Final · Componente 4)

`make chaos` ejecuta [`experimentos.sh`](experimentos.sh) bajo carga moderada constante ([`load/caos.js`](../load/caos.js): 10 pedidos/s durante 13 min a través del borde, con JWT, mTLS y WAF activos). Cada respuesta 201 registra el `pedido_id` confirmado al cliente para compararlo después con la base de datos (método de la Tarea 3).

| Experimento | Cómo se provoca | Hipótesis y criterio de éxito (definidos antes) |
|---|---|---|
| E1 Pérdida de capacidad de aplicación | Se eliminan a la fuerza la mitad de los Pods de `pedidos` y uno del orquestador | El servicio sigue respondiendo; errores dentro del presupuesto; las réplicas se reponen |
| E2 Caída del primario de PostgreSQL | `docker kill -s KILL` al contenedor líder de Patroni; se reincorpora a los 120 s | Conmutación ≤ 60 s (ADR-0002), 0 escrituras confirmadas perdidas, un solo primario |
| E3 Caída de un consumidor | Facturación en 0 réplicas (`autoscaling.keda.sh/paused-replicas=0`) durante ~90 s | 0 mensajes perdidos; la cola se vacía al volver; facturas = pedidos confirmados; 0 duplicados |

`make test` ejecuta [`prueba-humo.sh`](prueba-humo.sh): un pedido de extremo a extremo y su verificación en la base de datos.

## Hallazgo durante la corrida (R-40 de la Tarea 6, repetido)
Keycloak se había reiniciado poco antes. Una de las dos réplicas de istiod siguió con el JWKS anterior y los sidecars rechazaron tokens válidos (`Jwt verification fails`). El rechazo fue total de 15:33 a 15:37 y parcial durante el resto de la corrida. **E1 coincidió con esa ventana**, así que se repitió con [`experimento-e1.sh`](experimento-e1.sh) (4 min de carga) después de reiniciar istiod. E2 y E3 se evalúan sobre los pedidos confirmados, que es lo que mide su hipótesis (pérdida y duplicados), así que siguen siendo válidos. Corrección propuesta: reiniciar istiod de forma automática cuando Keycloak rota o se reinicia, o validar el JWKS con una sonda.

Resultados: `chaos/resultados/` (línea de tiempo, verificación en la BD, latencia de la capa de datos) y `load/resultados/caos-*`.
