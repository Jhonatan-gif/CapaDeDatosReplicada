# Resultados de la Tarea 3 · comparación con los objetivos y actualización Well-Architected

Fecha de los experimentos: 2026-12-02 · Entorno: Docker Desktop (8 vCPU, 12 GB), PostgreSQL 16.x, Patroni 4, pgBackRest 2.60.1.
Las cifras provienen de `data/evidencias/` y son reproducibles con los scripts de `data/scripts/`.

## Tabla 1. Objetivos (Tarea 1) frente a valores medidos

| Prueba | Objetivo (Tarea 1) | Medido (asíncrono) | Medido (síncrono ANY 1) | ¿Cumple? | Acción si no cumple / observación |
|---|---|---|---|---|---|
| RTO ante caída del primario | ≤ 15 min (Tabla 3); conmutación ≤ 60 s (ADR-0002) | 31,0 s (LAN) · 28,9 s (réplicas a 100 ms) | 25,8 s (LAN) · 29,0 s (100 ms) | Sí, ambos | Lo domina `ttl = 30 s`. Si se exigiera < 20 s: `ttl 20` y `loop_wait 5` |
| RPO ante caída del primario | ≤ 1 min | 0 (LAN) · **5 escrituras confirmadas perdidas = 0,1 s** (100 ms) | 0 · 0 | Sí en tiempo; **el asíncrono viola "no perder pedidos" (C2)** | Adoptar síncrono por quórum (ADR 0004) |
| Latencia p95 de escritura (BD) | < 400 ms (SLO-1, API) | 5,9 ms · 6,2 ms | 10,1 ms · 117,0 ms | Sí | Repetir la medición antes de poner una réplica en otra región |
| RTO de restauración PITR | ≤ 4 h (restauración desde respaldo, Tabla 3) | 8,9 s (50 mil filas) · 12,7 s (2 M filas, 477 MB de WAL) | — | Sí | Mantener el diferencial diario para acotar la reproducción del WAL |
| RPO de restauración PITR | ≤ 15 min (Tabla 3) | 0 transacciones perdidas antes del instante objetivo; WAL archivado ≤ 60 s (`archive_timeout`) | — | Sí | — |

**Cómo se midió**

- **RTO de failover**: desde el `kill -9` hasta la primera escritura confirmada por el nuevo primario, ambos en el reloj del cliente.
- **RPO de failover**: ids confirmados al cliente que no existen en el nuevo primario (comparación de conjuntos).
- **p95**: latencia de `INSERT` + `COMMIT` en régimen estable.
- **PITR**: desde que empieza `pgbackrest restore` hasta que la instancia sale de recuperación, verificado con conteo + md5 ordenado de toda la tabla.

## Análisis de las diferencias

1. **El asíncrono "cumple" el RPO de 1 min, pero no la intención del negocio.** Perder 5 escrituras en 0,1 s está dentro de 1 min, pero son pedidos que el cliente ya vio confirmados. La pérdida crece linealmente con el retraso de replicación, que en producción depende del RTT entre AZ y de los picos de carga. La Tarea 1 justificó el RPO de 1 min con "≈ 5 pedidos recapturables". El modo síncrono lo lleva a 0 por solo +4 ms de p95 dentro de la misma región, así que el modo asíncrono deja de ser la decisión adecuada (ADR 0004 modifica el ADR-0002).
2. **El RTO no lo determina la base de datos, sino la detección.** Entre 26 y 31 s en todos los casos: es el `ttl` de Patroni. La promoción y la reconexión vía HAProxy (`inter 1s fall 2`) suman menos de 3 s.
3. **La fórmula del enunciado sobrestima la pérdida.** `ULTIMO_ACK − count(*)` dio 474, 387, 440 y 439 "pérdidas", que en realidad eran los intentos fallidos durante la conmutación (ids no confirmados). La pérdida real se mide comparando el conjunto de ids confirmados.
4. **Medir en la LAN ocultó el problema.** Con < 1 ms entre nodos, el asíncrono no perdió nada. Solo al emular la distancia entre AZ y una caída abrupta (descarte del WAL en vuelo) apareció la pérdida. Un `docker kill` "limpio" dejaba salir los paquetes en cola, y la primera repetición con 100 ms dio 0 pérdidas (`descartado`, documentado).
5. **La PITR está muy por debajo del objetivo, pero es optimista.** La base es pequeña (31 MB) y el repositorio está en la misma máquina. La reproducción del WAL (≈ 69 MB/s) dominó en la prueba grande. Con un diferencial diario, el peor caso es reproducir un día de WAL: con el volumen de LogiAndes (~2 500 pedidos/día) son pocos MB. El RTO real lo dominarán la detección del error y la decisión humana, que no se miden aquí.
6. **El antiguo primario se reintegró solo en los 4 casos** con `pg_rewind` (requiere `data-checksums` y `wal_log_hints`), sin reconstruirse desde cero.

## Actualización de la revisión Well-Architected (Tarea 1, sección 5)

| ID | Riesgo (Tarea 1) | Estado tras la Tarea 3 | Evidencia / pendiente |
|---|---|---|---|
| R-04 | HRI · Conmutación y restauración nunca probadas | **Parcialmente cerrado** | Failover bajo carga (4 escenarios) y PITR (2 volúmenes) medidos y reproducibles. Pendiente en T4: simulacro en AWS desde el repositorio replicado en us-east-2 |
| R-08 | HRI · Datos personales sin protección | **Parcialmente mitigado** | TLS 1.3 en cliente y replicación, SCRAM, `pg_hba` de mínimo privilegio, repositorio cifrado AES-256. Pendiente: clasificación de datos y retención (no técnico) |
| R-01 | HRI · BD de rastreo en un solo nodo | **Abierto** | La plantilla Patroni + pgBackRest de este entregable es reutilizable para TimescaleDB. Se reprograma para la T4 |
| R-14 | MRI · Histórico GPS sin particionar | **Abierto** | Fuera del alcance de la BD transaccional. Se reprograma para la T4 |
| R-09 | HRI · Secretos sin gestor | Mitigado en el repositorio (sin secretos en Git) | La clave de cifrado de pgBackRest vive en `.env` local. En T4 pasa a Vault |

**Riesgos nuevos detectados en la Tarea 3**

| ID | Pilar | Hallazgo | Severidad | Acción | Tarea |
|---|---|---|---|---|---|
| R-20 | Fiabilidad | HAProxy en una sola instancia: es un SPOF del punto de acceso rw/ro | HRI | 2 HAProxy + keepalived (VIP) o NLB interno de AWS frente a los nodos | T4 |
| R-21 | Fiabilidad | Si caen las 2 réplicas, Patroni degrada a asíncrono en silencio | MRI | Alerta si `synchronous_standby_names` está vacío o `replay_lag > 30 s` | T6 / PF |
| R-22 | Seguridad | API REST de Patroni (8008) sin TLS ni autenticación dentro de la subred de datos | MRI | `restapi.certfile` + `authentication` y reglas de grupo de seguridad | T4 |
| R-23 | Fiabilidad | Repositorio de respaldos en MinIO de un solo nodo (provisional) | HRI | MinIO distribuido + Vault y replicación a us-east-2 | T4 (planificado) |
| R-24 | Excelencia operativa | El RTO de PITR no incluye detección ni decisión humana | MRI | Runbook de PITR con tiempos objetivo por fase y simulacro mensual | T4 |
