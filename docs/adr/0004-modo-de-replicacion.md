# ADR 0004 · Modo de replicación de la capa de datos transaccional

- **Estado:** Propuesto. Pasa a *Aceptado* cuando se completen las cifras marcadas con ⟨…⟩ usando `data/evidencias/tabla1.md`.
- **Fecha:** 2026-12-02
- **Relacionado con:** Tarea 1 (Tabla 3: BD transaccional RTO ≤ 15 min y RPO ≤ 1 min ante falla de AZ; SLO-1 con p95 < 400 ms), ADR-0002, Tarea 2 (subred de datos 10.0.21.0/24), Tarea 5 (patrón outbox del ADR-0001)
- **Modifica:** el ADR-0002 en lo relativo al modo de replicación de la BD transaccional

## Contexto

El ADR-0002 aceptó la replicación **asíncrona** con un RPO de hasta 1 min, porque con **dos nodos** la replicación síncrona bloquearía las escrituras si cayera la réplica. En la Tarea 3 el clúster tiene **tres nodos** (un primario y dos réplicas). Eso deja sin efecto esa restricción: con quórum `ANY 1`, la caída de una réplica ya no bloquea las escrituras. Además, el criterio de cumplimiento del ADR-0002 exige *"conmutación ≤ 60 s y ninguna transacción confirmada perdida más allá del RPO"*, y este ADR lo contrasta con mediciones reales (riesgo R-04).

El clúster `pg-pedidos` (PostgreSQL 16 gestionado por Patroni, 1 primario y 2 réplicas) guarda pedidos, pagos y estados de envío de LogiAndes. Hay que decidir si el primario espera a que una réplica confirme el WAL antes de responder el `COMMIT`:

- **Asíncrono:** el `COMMIT` solo espera al disco local. Si el primario cae, se pierden las transacciones confirmadas que aún no llegaron a la réplica que se promueve.
- **Síncrono con quórum (`ANY 1`):** el `COMMIT` espera a que al menos 1 de las 2 réplicas haya escrito el WAL. Patroni solo promueve un miembro del quórum, así que no se pierden escrituras confirmadas, a cambio de un viaje de ida y vuelta más en cada escritura.

Medimos ambos modos con el mismo método (`data/scripts/experimento-failover.sh`, ⟨50⟩ escrituras/s y `kill -9` del primario a los 40 s):

| Métrica | Asíncrono | Síncrono (ANY 1) | Objetivo |
|---|---|---|---|
| RTO de conmutación | ⟨…⟩ s | ⟨…⟩ s | ≤ 60 s (ADR-0002) · ≤ 15 min (Tarea 1) |
| Escrituras confirmadas perdidas (RPO) | ⟨…⟩ (⟨…⟩ s) | ⟨…⟩ | ≤ 1 min |
| Latencia p50 / p95 de escritura | ⟨…⟩ / ⟨…⟩ ms | ⟨…⟩ / ⟨…⟩ ms | p95 < 400 ms |
| Reincorporación del antiguo primario | ⟨réplica / pg_rewind⟩ | ⟨…⟩ | — |

## Alternativas consideradas

1. **Todo asíncrono.** Ofrece la menor latencia y el primario no se bloquea si caen las réplicas. Su desventaja es que el RPO no es cero: depende del retraso de replicación en el momento de la caída. Un pedido o un pago confirmado al cliente puede desaparecer, y en la Tarea 5 eso rompería la garantía del outbox (evento publicado sin fila de origen).
2. **Todo síncrono con `synchronous_mode: quorum`, `ANY 1` entre 2 réplicas (elegida).** Da RPO = 0 ante la caída de un nodo. Con dos réplicas en el quórum, la pérdida de una no detiene las escrituras. El coste es un RTT de red extra por `COMMIT` (en la misma subred: ⟨…⟩ ms medidos).
3. **Síncrono estricto (`FIRST 1`, una sola réplica nombrada) o `synchronous_mode_strict`.** Es igual de durable, pero si cae esa réplica (o las dos, en modo estricto) se bloquean todas las escrituras. Se descarta porque perjudica la disponibilidad sin aportar más durabilidad que el quórum.
4. **Combinación por tipo de transacción** con `synchronous_commit`: el clúster queda en quórum y las transacciones no críticas lo relajan con `SET LOCAL synchronous_commit = local`. Se adopta como complemento de la alternativa 2.

## Decisión

- El clúster opera en **`synchronous_mode: quorum`, `synchronous_node_count: 1`** (`ANY 1 (réplicas)`), con `synchronous_commit = on` por defecto.
- **Críticas** (pedidos, pagos, tabla outbox de la Tarea 5): mantienen `synchronous_commit = on`.
- **No críticas y regenerables** (telemetría de rastreo GPS, auditoría de lectura, cachés materializadas): usan `SET LOCAL synchronous_commit = local` dentro de su transacción. Se acepta perder unos segundos de estos datos a cambio de menor latencia.
- `archive_timeout = 60 s` y el archivado asíncrono de pgBackRest acotan la pérdida a ≤ 1 min si se pierde el clúster completo y hay que restaurar desde el repositorio.

## Consecuencias

- ✅ RPO = 0 ante la caída del primario (medido: ⟨…⟩ escrituras perdidas en modo síncrono frente a ⟨…⟩ en asíncrono).
- ✅ El RTO no cambia de forma relevante entre modos: lo dominan `ttl = 30 s` y `loop_wait = 10 s` de Patroni (medido ⟨…⟩ s), frente al criterio de ≤ 60 s del ADR-0002 y al RTO de 15 min de la Tarea 1.
- ⚠️ La latencia de escritura sube ⟨…⟩ ms en p95. Sigue dentro del presupuesto de 400 ms de la API mientras las réplicas estén en la misma región o zona. **Restricción:** no se añade una réplica remota (otra región) al quórum sin repetir esta medición.
- ⚠️ Si caen las dos réplicas, Patroni degrada a asíncrono (no estricto) para no bloquear las escrituras. Esa ventana debe alertarse (monitoreo de `synchronous_standby_names` vacío en la Tarea 6).
- 🔁 Si se necesitara un RTO menor, se puede bajar `ttl` a 20 s y `loop_wait` a 5 s, aceptando más riesgo de conmutaciones falsas ante pausas de red.

## Verificación

Repetir `scripts/experimento-failover.sh sync` en el Proyecto Final (prueba de resiliencia obligatoria). El ADR se revisa si el RPO síncrono deja de ser 0 o si el p95 supera 400 ms.
