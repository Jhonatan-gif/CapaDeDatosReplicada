# ADR-0004: Infraestructura base como código, sin NAT Gateway y con balanceador HAProxy

- **Estado:** Aceptado (Tarea 2, diciembre de 2026)
- **Relacionado con:** ADR-0002 (multi-AZ) y ADR-0003 (AWS us-east-1); los complementa y no los reemplaza.

## Contexto
La Tarea 1 identificó el cómputo de un solo nodo y el NAT Gateway único como puntos únicos de falla, con un presupuesto ≤ USD 700/mes. La Tarea 2 exige reproducibilidad total con OpenTofu, red segmentada en tres capas, ≥ 2 nodos en AZ distintas, acceso solo por bastión y estado remoto con bloqueo.

## Decisión
1. **IaC con OpenTofu ≥ 1.10**: módulos `network` y `compute`, entorno `envs/dev`; estado en S3 con `use_lockfile` y cifrado AES-GCM del lado del cliente (bloque `encryption`).
2. **Nodos de aplicación con `for_each`** sobre las AZ `us-east-1a` y `us-east-1b`, con IP privada fija para que un nodo recreado se reincorpore sin reconfigurar el balanceador.
3. **Sin NAT Gateway**: las subredes privadas no tienen ruta por defecto; los paquetes se obtienen por un **endpoint de gateway de S3** limitado a los repositorios de Amazon Linux 2023.
4. **Balanceador HAProxy** en una instancia (por costo) con health checks HTTP sobre `/healthz` (10 s × 2); el **ALB** queda como opción (`lb_tipo = "alb"`).
5. **Subred de datos en ambas AZ**, aislada y con NACL, reservada para el clúster Patroni de la Tarea 3.

## Consecuencias
- (+) Se elimina el SPOF del cómputo y el del NAT Gateway; costo de red adicional USD 0.
- (+) El entorno se crea y destruye solo con `tofu apply` / `tofu destroy`.
- (−) HAProxy en una sola instancia es un SPOF del balanceador: aceptado para `dev`; en producción se usará ALB.
- (−) Sin salida a Internet, los nodos no alcanzan APIs externas (p. ej., el SRI para facturación). Cuando la Tarea 3 o el Proyecto Final lo requieran, se evaluarán endpoints de interfaz o un NAT por AZ.
