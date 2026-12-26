# LogiAndes · Proyecto integrador

| Entregable | Contenido | Ubicación |
|---|---|---|
| 3 · Capa de datos replicada y tolerante a fallos | PostgreSQL 16 + Patroni + etcd + HAProxy + pgBackRest → S3 | [`data/`](data/README.md) |
| Informe técnico (PDF) | Tarea 3 | [`docs/informe/Tipan_Jhonatan_Tarea3.pdf`](docs/informe/Tipan_Jhonatan_Tarea3.pdf) |
| Resultados y Tabla 1 | Comparación con objetivos y actualización Well-Architected | [`docs/resultados-tarea3.md`](docs/resultados-tarea3.md) |
| ADR 0004 · Modo de replicación | Síncrono por quórum (ANY 1) + `synchronous_commit` por tipo de transacción | [`docs/adr/0004-modo-de-replicacion.md`](docs/adr/0004-modo-de-replicacion.md) |
| 4 · Almacenamiento de objetos seguro y gestión de claves | MinIO distribuido (4 × 1, EC:2, TLS) + KES (mTLS) + Vault (Raft, Shamir 3/5); buckets, cuotas, IAM, SSE-KMS, rotación; pgBackRest repo2 | [`storage/`](storage/README.md) |
| Informe técnico (PDF) | Tarea 4 | [`docs/informe/Tipan_Jhonatan_Tarea4.pdf`](docs/informe/Tipan_Jhonatan_Tarea4.pdf) |
| Resultados de la Tarea 4 | Requisitos frente a evidencias y riesgos | [`docs/resultados-tarea4.md`](docs/resultados-tarea4.md) |
| ADR 0005 · Residencia de datos | Datos en AWS us-east-1 + us-east-2; claves bajo custodia de LogiAndes (Vault) | [`docs/adr/0005-residencia-de-datos.md`](docs/adr/0005-residencia-de-datos.md) |
| ADR 0007 · Plataforma de almacenamiento (0006 en `entregable-4`) | MinIO 2025-04-22 + KES compilado + Vault 1.18 frente a Garage, SeaweedFS y Ceph | [`docs/adr/0007-plataforma-de-almacenamiento-de-objetos.md`](docs/adr/0007-plataforma-de-almacenamiento-de-objetos.md) |
| 5 · Integración asíncrona con bus de eventos y SAGA | RabbitMQ 4.1.8 (3 nodos, colas de quórum, TLS, DLX/DLQ, reintentos 5 s/30 s/2 min) + servicios Python con outbox, consumo idempotente y SAGA orquestada | [`messaging/`](messaging/README.md) · [`services/`](services/README.md) |
| Informe técnico (PDF) | Tarea 5 | [`docs/informe/Tipan_Jhonatan_Tarea5.pdf`](docs/informe/Tipan_Jhonatan_Tarea5.pdf) |
| Resultados de la Tarea 5 | Tabla 1 de no pérdida, 3 corridas con fallas, Well-Architected | [`docs/resultados-tarea5.md`](docs/resultados-tarea5.md) |
| ADR 0006 · Coordinación de la SAGA | Parallel Saga (aeo, Ford et al.) orquestada frente a Anthology (coreografía) y Fairy Tale | [`docs/adr/0006-coordinacion-saga.md`](docs/adr/0006-coordinacion-saga.md) |
| Catálogo de eventos y comandos | 15 mensajes versionados con JSON Schema | [`messaging/catalogo/CATALOGO.md`](messaging/catalogo/CATALOGO.md) |
| Runbook de mensajería | DLQ, reinyección, caída de nodo y rebalanceo de líderes | [`docs/runbooks/mensajeria-dlq.md`](docs/runbooks/mensajeria-dlq.md) |
| Enmienda al ADR-0003 | Cambio de custodio de claves (AWS KMS → Vault/KES) | [`docs/adr/0003-modelo-de-despliegue-enmienda-t4.md`](docs/adr/0003-modelo-de-despliegue-enmienda-t4.md) |
| Runbook de claves | Desellado, rotación, retiro, respaldo y recuperación de claves | [`docs/runbooks/gestion-de-claves.md`](docs/runbooks/gestion-de-claves.md) |

Objetivos heredados de la Tarea 1: **RTO ≤ 15 min** (BD transaccional, falla de AZ; conmutación ≤ 60 s según ADR-0002), **RPO ≤ 1 min**; restauración desde respaldo RTO ≤ 4 h / RPO ≤ 15 min; **p95 de escritura < 400 ms (API)**.
Red heredada de la Tarea 2: subred de datos **10.0.21.0/24**, subred de aplicación **10.0.11.0/24**. La Tarea 4 agrega **10.0.22.0/24** (almacenamiento) y **10.0.23.0/24** (claves); la Tarea 5, **10.0.13.0/24** (mensajería).

Puesta en marcha completa: `cd data && docker compose up -d`; `bash storage/scripts/levantar.sh`; mensajería y servicios según [`messaging/README.md`](messaging/README.md) y [`services/README.md`](services/README.md).

Etiquetas de entrega: `entregable-3`, `entregable-4`, `entregable-5`.
