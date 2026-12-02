# Tabla 1. Objetivos (Tarea 1) frente a valores medidos

| Prueba | Objetivo (Tarea 1) | Medido (asíncrono) | Medido (síncrono) | ¿Cumple? | Acción si no cumple |
|---|---|---|---|---|---|
| RTO ante caída del primario | ≤ 15 min (conmutación ≤ 60 s, ADR-0002) | 30.987 s | 25.781 s | Sí | |
| RPO ante caída del primario | ≤ 1 min | 0 escrituras (0.0 s) | 0 escrituras (0.0 s) | Sí | |
| Latencia p95 de escritura | < 400 ms (API) | 5.85 ms | 10.05 ms | Sí | |
| RTO de restauración PITR | ≤ 4 h (backup/restore, Tabla 3) | 12.7 s | — | Sí | |
| RPO de restauración PITR | ≤ 15 min (Tabla 3) | 0 tx (3.376 s) | — | Sí | |

Fuentes: failover-async-20261202-081529, failover-sync-20261202-081856, pitr-20261202-085413
