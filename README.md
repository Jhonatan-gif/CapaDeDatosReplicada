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
| ADR 0005b · Plataforma de almacenamiento (0006 en `entregable-4`, 0007 en `entregable-5`) | MinIO 2025-04-22 + KES compilado + Vault 1.18 frente a Garage, SeaweedFS y Ceph | [`docs/adr/0005b-plataforma-de-almacenamiento-de-objetos.md`](docs/adr/0005b-plataforma-de-almacenamiento-de-objetos.md) |
| 5 · Integración asíncrona con bus de eventos y SAGA | RabbitMQ 4.1.8 (3 nodos, colas de quórum, TLS, DLX/DLQ, reintentos 5 s/30 s/2 min) + servicios Python con outbox, consumo idempotente y SAGA orquestada | [`messaging/`](messaging/README.md) · [`services/`](services/README.md) |
| Informe técnico (PDF) | Tarea 5 | [`docs/informe/Tipan_Jhonatan_Tarea5.pdf`](docs/informe/Tipan_Jhonatan_Tarea5.pdf) |
| Resultados de la Tarea 5 | Tabla 1 de no pérdida, 3 corridas con fallas, Well-Architected | [`docs/resultados-tarea5.md`](docs/resultados-tarea5.md) |
| ADR 0006 · Coordinación de la SAGA | Parallel Saga (aeo, Ford et al.) orquestada frente a Anthology (coreografía) y Fairy Tale | [`docs/adr/0006-coordinacion-saga.md`](docs/adr/0006-coordinacion-saga.md) |
| Catálogo de eventos y comandos | 15 mensajes versionados con JSON Schema | [`messaging/catalogo/CATALOGO.md`](messaging/catalogo/CATALOGO.md) |
| Runbook de mensajería | DLQ, reinyección, caída de nodo y rebalanceo de líderes | [`docs/runbooks/mensajeria-dlq.md`](docs/runbooks/mensajeria-dlq.md) |
| 6 · Borde seguro y comunicación Zero Trust | Servicios de la T5 en Kubernetes (kind) con Istio 1.32 (mTLS STRICT, autorización por identidad), Keycloak 26.4 (OIDC, PKCE, credenciales de cliente) y borde Nginx + ModSecurity + OWASP CRS 4.32 con limitación de tasa | [`k8s/`](k8s/README.md) |
| Informe técnico (PDF) | Tarea 6 | [`docs/informe/Tipan_Jhonatan_Tarea6.pdf`](docs/informe/Tipan_Jhonatan_Tarea6.pdf) |
| Resultados de la Tarea 6 | Ajuste del WAF en 3 fases, plan de pruebas de seguridad, hallazgos y Well-Architected | [`docs/resultados-tarea6.md`](docs/resultados-tarea6.md) |
| Informe técnico (PDF) | Tarea 7 | [`docs/informe/Tipan_Jhonatan_Tarea7.pdf`](docs/informe/Tipan_Jhonatan_Tarea7.pdf) |
| Resultados de la Tarea 7 | Dimensionamiento, HPA, KEDA, pruebas de carga, ajuste y Well-Architected (eficiencia) | [`docs/resultados-tarea7.md`](docs/resultados-tarea7.md) |
| ADR 0008 | Estrategia de escalado | [`docs/adr/0008-estrategia-de-escalado.md`](docs/adr/0008-estrategia-de-escalado.md) |
| **Proyecto Final** | Informe integrador | [`docs/informe/Tipan_Jhonatan_ProyectoFinal.pdf`](docs/informe/Tipan_Jhonatan_ProyectoFinal.pdf) |
| Operación | `make up · test · chaos · load · down` | [`Makefile`](Makefile) |
| Observabilidad | Tablero, reglas SLO y alertas por tasa de consumo | [`observability/`](observability/README.md) |
| Resiliencia | Experimentos E1–E3 y prueba de humo | [`chaos/`](chaos/README.md) |
| Arquitectura (T1) e IaC (T2) | C4, ADR 0001–0003b, revisión Well-Architected; OpenTofu | [`docs/arquitectura.md`](docs/arquitectura.md), [`infra/`](infra/README.md) |
| Escalado y carga | HPA, ScaledObjects, reglas del adaptador; scripts de k6 | [`scaling/`](scaling/README.md), [`load/`](load/README.md) |
| ADR 0007 · Malla de servicios | Istio (sidecar, perfil minimal) frente a Linkerd y sin malla | [`docs/adr/0007-malla-de-servicios.md`](docs/adr/0007-malla-de-servicios.md) |
| ADR 0007b · Ubicación de la validación del JWT | Sidecar de cada servicio + pre-filtro en el borde | [`docs/adr/0007b-ubicacion-validacion-jwt.md`](docs/adr/0007b-ubicacion-validacion-jwt.md) |
| ADR 0007c · Nivel de paranoia del CRS | PL1 en bloqueo, PL2 en detección, exclusiones por regla + campo + ruta | [`docs/adr/0007c-nivel-de-paranoia-crs.md`](docs/adr/0007c-nivel-de-paranoia-crs.md) |
| Enmienda T6 al ADR-0003 | k3s sobre las VM de la T2 en producción, NLB delante del borde | [`docs/adr/0003-modelo-de-despliegue-enmienda-t6.md`](docs/adr/0003-modelo-de-despliegue-enmienda-t6.md) |
| Modelo de amenazas STRIDE | 17 amenazas con control, prueba y riesgo residual | [`docs/modelo-amenazas-stride.md`](docs/modelo-amenazas-stride.md) |
| Runbook del borde y la malla | WAF, exclusiones, límites, certificados, Keycloak y denegaciones de la malla | [`docs/runbooks/borde-y-malla.md`](docs/runbooks/borde-y-malla.md) |
| Enmienda al ADR-0003 | Cambio de custodio de claves (AWS KMS → Vault/KES) | [`docs/adr/0003-modelo-de-despliegue-enmienda-t4.md`](docs/adr/0003-modelo-de-despliegue-enmienda-t4.md) |
| Runbook de claves | Desellado, rotación, retiro, respaldo y recuperación de claves | [`docs/runbooks/gestion-de-claves.md`](docs/runbooks/gestion-de-claves.md) |

Objetivos heredados de la Tarea 1: **RTO ≤ 15 min** (BD transaccional, falla de AZ; conmutación ≤ 60 s según ADR-0002), **RPO ≤ 1 min**; restauración desde respaldo RTO ≤ 4 h / RPO ≤ 15 min; **p95 de escritura < 400 ms (API)**.
Red heredada de la Tarea 2: subred de datos **10.0.21.0/24**, subred de aplicación **10.0.11.0/24**. La Tarea 4 agrega **10.0.22.0/24** (almacenamiento) y **10.0.23.0/24** (claves); la Tarea 5, **10.0.13.0/24** (mensajería). La Tarea 6 conecta el nodo de Kubernetes a las redes de aplicación y mensajería (10.0.11.60 y 10.0.13.60).

Puesta en marcha completa con un solo comando: `make up` (ver [`Makefile`](Makefile)). Detalle por componente: `cd data && docker compose up -d`; `bash storage/scripts/levantar.sh`; mensajería y servicios según [`messaging/README.md`](messaging/README.md) y [`services/README.md`](services/README.md). Desde la Tarea 6 los servicios corren en Kubernetes: `bash k8s/scripts/levantar.sh` (ver [`k8s/README.md`](k8s/README.md)).

Etiquetas de entrega: `entregable-3`, `entregable-4`, `entregable-5`, `entregable-6`, `entregable-7`, `proyecto-final`.
