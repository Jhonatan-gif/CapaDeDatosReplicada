# LogiAndes · Proyecto integrador

| Entregable | Contenido | Ubicación |
|---|---|---|
| 3 · Capa de datos replicada y tolerante a fallos | PostgreSQL 16 + Patroni + etcd + HAProxy + pgBackRest → S3 | [`data/`](data/README.md) |
| Informe técnico (PDF) | Tarea 3 | [`docs/informe/Tipan_Jhonatan_Tarea3.pdf`](docs/informe/Tipan_Jhonatan_Tarea3.pdf) |
| Resultados y Tabla 1 | Comparación con objetivos y actualización Well-Architected | [`docs/resultados-tarea3.md`](docs/resultados-tarea3.md) |
| ADR 0004 · Modo de replicación | Síncrono por quórum (ANY 1) + `synchronous_commit` por tipo de transacción | [`docs/adr/0004-modo-de-replicacion.md`](docs/adr/0004-modo-de-replicacion.md) |

Objetivos heredados de la Tarea 1: **RTO ≤ 15 min** (BD transaccional, falla de AZ; conmutación ≤ 60 s según ADR-0002), **RPO ≤ 1 min**; restauración desde respaldo RTO ≤ 4 h / RPO ≤ 15 min; **p95 de escritura < 400 ms (API)**.
Red heredada de la Tarea 2: subred de datos **10.0.21.0/24**, subred de aplicación **10.0.11.0/24**.

Etiqueta de entrega: `entregable-3`.
