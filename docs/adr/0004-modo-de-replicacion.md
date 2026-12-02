# ADR 0004 · Modo de replicación de la capa de datos transaccional

- **Estado:** Aceptado
- **Fecha:** 2026-12-02
- **Relacionado con:** Tarea 1 (Tabla 3: BD transaccional RTO ≤ 15 min y RPO ≤ 1 min ante falla de AZ; SLO-1 con p95 < 400 ms), ADR-0002, Tarea 2 (subred de datos 10.0.21.0/24), Tarea 5 (patrón outbox del ADR-0001)
- **Modifica:** el ADR-0002 en lo relativo al modo de replicación de la BD transaccional
- **Evidencias:** `data/evidencias/` (experimentos del 2026-12-02)

## Contexto

El ADR-0002 aceptó la replicación **asíncrona** con un RPO de hasta 1 min, porque con **dos nodos** la replicación síncrona bloquearía las escrituras si cayera la réplica. En la Tarea 3 el clúster tiene **tres nodos** (un primario y dos réplicas). Eso deja sin efecto esa restricción: con quórum `ANY 1`, la caída de una réplica ya no bloquea las escrituras. Además, el criterio de cumplimiento del ADR-0002 exige *"conmutación ≤ 60 s y ninguna transacción confirmada perdida más allá del RPO"*, y este ADR lo contrasta con mediciones reales (riesgo R-04).

El clúster `pg-pedidos` (PostgreSQL 16 gestionado por Patroni, 1 primario y 2 réplicas) guarda pedidos, clientes y estado de comprobantes de LogiAndes. Hay que decidir si el primario espera a que una réplica confirme el WAL antes de responder el `COMMIT`:

- **Asíncrono:** el `COMMIT` solo espera al disco local. Si el primario cae, se pierden las transacciones confirmadas que aún no llegaron a la réplica que se promueve.
- **Síncrono con quórum (`ANY 1`):** el `COMMIT` espera a que al menos 1 de las 2 réplicas haya escrito el WAL. Patroni solo promueve un miembro del quórum, así que no se pierden escrituras confirmadas, a cambio de un viaje de ida y vuelta más en cada escritura.

### Mediciones

Método (`data/scripts/experimento-failover.sh`): un generador en la subred de aplicación escribe 50 escrituras/s contra HAProxy rw, y a los 40 s se mata el primario con `kill -9` (SIGKILL del nodo completo). Se repitió en dos condiciones de red: la **LAN** del laboratorio (latencia < 1 ms entre nodos) y con **100 ms** inyectados con `tc netem` en el tráfico primario → réplicas, para emular réplicas en otra zona o región. En el escenario de 100 ms, la caída además descarta el WAL en vuelo, como una VM que pierde energía.

| Escenario | RTO de conmutación | Escrituras confirmadas perdidas | p50 / p95 de escritura | Reincorporación del antiguo primario |
|---|---|---|---|---|
| Asíncrono · LAN | 31,0 s | 0 | 3,8 / 5,9 ms | réplica vía `pg_rewind` |
| Síncrono ANY 1 · LAN | 25,8 s | 0 | 6,3 / 10,1 ms | réplica vía `pg_rewind` |
| Asíncrono · réplicas a 100 ms | 28,9 s | **5** (ventana 0,1 s) | 3,9 / 6,2 ms | réplica vía `pg_rewind` |
| Síncrono ANY 1 · réplicas a 100 ms | 29,0 s | **0** | 111,9 / 117,0 ms | réplica vía `pg_rewind` |
| **Objetivo** | ≤ 60 s (ADR-0002) · ≤ 15 min (T1) | RPO ≤ 1 min | p95 < 400 ms | — |

Hallazgos:

1. **El modo asíncrono pierde escrituras confirmadas**, en proporción al retraso de replicación: 5 escrituras ≈ 100 ms de datos. En la LAN no se observó pérdida porque el retraso es de microsegundos, pero eso no garantiza nada en producción, donde las réplicas estarán en otra AZ (ADR-0003).
2. **El síncrono por quórum no perdió ninguna escritura confirmada** en ningún escenario. Su coste es un RTT por `COMMIT`: +4 ms en p95 en la LAN y +111 ms con réplicas a 100 ms. Ambos quedan dentro del presupuesto de 400 ms del SLO-1.
3. **El RTO no depende del modo**: está entre 26 y 31 s porque lo domina el `ttl = 30 s` de Patroni (el bloqueo de líder debe expirar). Cumple el criterio de ≤ 60 s del ADR-0002 con un margen del 48 %.
4. En los 4 casos el antiguo primario volvió como réplica de forma automática, usando `pg_rewind` (exit code 0) para descartar su línea de tiempo divergente, sin clonarse de nuevo.

## Alternativas consideradas

1. **Todo asíncrono (decisión original del ADR-0002).** Ofrece la menor latencia y el primario no se bloquea si caen las réplicas. Su desventaja es que el RPO no es cero: se midió pérdida de escrituras confirmadas con réplicas a 100 ms. Un pedido o un comprobante confirmado al cliente puede desaparecer, y en la Tarea 5 eso rompería la garantía del outbox (evento publicado sin fila de origen).
2. **Síncrono con `synchronous_mode: quorum`, `ANY 1` entre 2 réplicas (elegida).** RPO = 0 medido. Con dos réplicas en el quórum, la pérdida de una no detiene las escrituras. Coste medido: +4 ms de p95 en la misma zona.
3. **Síncrono estricto (`FIRST 1`, una sola réplica nombrada) o `synchronous_mode_strict`.** Es igual de durable, pero si cae esa réplica (o las dos, en modo estricto) se bloquean todas las escrituras. Se descarta porque perjudica la disponibilidad (SLO-1) sin aportar más durabilidad que el quórum.
4. **Combinación por tipo de transacción** con `synchronous_commit`: el clúster queda en quórum y las transacciones no críticas lo relajan con `SET LOCAL synchronous_commit = local`. Se adopta como complemento de la alternativa 2.

## Decisión

- El clúster opera en **`synchronous_mode: quorum`, `synchronous_node_count: 1`** (`ANY 1 (réplicas)`), con `synchronous_commit = on` por defecto.
- **Críticas** (pedidos, clientes, estado de comprobantes, tabla outbox de la Tarea 5): mantienen `synchronous_commit = on`.
- **No críticas y regenerables** (registros de auditoría de consultas, sesiones, notificaciones reenviables): pueden usar `SET LOCAL synchronous_commit = local` dentro de su transacción. Se acepta perder unos cientos de milisegundos de estos datos a cambio de menor latencia.
- `archive_timeout = 60 s` y el archivado continuo de pgBackRest acotan la pérdida a ≤ 1 min si se pierde el clúster completo y hay que restaurar desde el repositorio (RPO regional ≤ 15 min de la Tarea 1, con holgura).

## Consecuencias

- ✅ RPO = 0 ante la caída del primario (0 escrituras perdidas en modo síncrono frente a 5 en asíncrono con réplicas a 100 ms).
- ✅ RTO de 26 a 31 s, dentro del criterio de ≤ 60 s del ADR-0002 y muy por debajo del RTO de 15 min de la Tarea 1.
- ⚠️ La latencia p95 de escritura pasa de 5,9 a 10,1 ms en la misma zona. Con réplicas a 100 ms sube a 117 ms, todavía < 400 ms. **Restricción:** antes de mover una réplica a otra región (> 100 ms de RTT) hay que repetir la medición. El RTT entre us-east-1a y 1b es de ~1-2 ms, así que no se espera problema dentro de us-east-1.
- ⚠️ Con un cliente secuencial a 117 ms por `COMMIT`, el rendimiento por conexión baja a ~9 escrituras/s (en el experimento de 100 ms se confirmaron 4 388 escrituras frente a ~6 000). La API debe usar un pool de conexiones. El pico de LogiAndes (≈ 3 × 2 500 pedidos/día) es de menos de 1 pedido/s, muy lejos de ese límite.
- ⚠️ Si caen las dos réplicas, Patroni degrada a asíncrono (no estricto) para no bloquear las escrituras. Esa ventana debe alertarse: alerta si `synchronous_standby_names` está vacío o si `pg_stat_replication.replay_lag > 30 s` (función de aptitud del ADR-0002).
- 🔁 Si se necesitara un RTO menor, se puede bajar `ttl` a 20 s y `loop_wait` a 5 s, aceptando más riesgo de conmutaciones falsas ante pausas de red.

## Verificación

Repetir `scripts/experimento-failover.sh sync` (y con `RETARDO_MS` igual al RTT real entre AZ) en el Proyecto Final, donde es una prueba de resiliencia obligatoria. Este ADR se revisa si el RPO síncrono deja de ser 0, si el p95 supera 400 ms o si la conmutación supera 60 s.
