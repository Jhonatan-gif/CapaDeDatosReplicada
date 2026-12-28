# Runbook · Presupuesto de error del SLO-1 (API de pedidos)

SLO-1: respuestas no-5xx con latencia < 400 ms / solicitudes válidas ≥ 99,9 % en 30 días (presupuesto 0,1 % ≈ 43 min/mes).

## Consumo rápido
`PresupuestoErrorConsumoRapido` (página): al ritmo actual se agota el 2 % del presupuesto en 1 h.
1. Abrir el tablero **LogiAndes · Operación**: ¿errores 5xx o latencia? ¿coincide con un despliegue?
2. 5xx: `kubectl -n logiandes get pods` (reinicios, Pods no listos) y `docker exec -u postgres pg1 patronictl list` (¿conmutación en curso?). Si hay conmutación, esperar ≤ 60 s (ADR-0002) y verificar que HAProxy apunta al nuevo primario.
3. Latencia: CPU del nodo > 90 % → capacidad agotada (PERF-5). Mitigar: detener cargas no productivas; en producción, Cluster Autoscaler.
4. Despliegue reciente: revertir (`kubectl rollout undo deploy/<servicio>`).
5. Registrar el incidente y el presupuesto consumido.

## Consumo medio
`PresupuestoErrorConsumoMedio` (página): 5 % en 6 h. Mismos pasos; revisar colas (orquestador) y conexiones a PostgreSQL (máx. 100).

## Consumo lento
`PresupuestoErrorConsumoLento` (ticket): degradación sostenida. Revisar tendencias de p95 por ruta y planificar capacidad (requests, réplicas máximas, PgBouncer).

## Política de presupuesto
Si el presupuesto restante cae por debajo del 25 %, se congelan los cambios no urgentes hasta recuperarlo.
