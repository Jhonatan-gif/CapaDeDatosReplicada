# ADR-0002: Combinar alta disponibilidad multi-AZ con respaldo y restauración interregional por servicio

Estado: Aceptado      Fecha: 2026-12-01

## Contexto

Los objetivos de recuperación (sección 3 del documento) distinguen dos escenarios: **falla de una zona de disponibilidad (AZ)**, que es el evento más probable, y **desastre regional**, menos probable pero de mayor impacto. Objetivos vigentes:

| Almacén | RTO (AZ / región) | RPO (AZ / región) |
|---|---|---|
| BD transaccional (PostgreSQL) | ≤ 15 min / ≤ 4 h | ≤ 1 min / ≤ 15 min |
| BD de rastreo (TimescaleDB) | ≤ 1 h / ≤ 8 h | ≤ 15 min / ≤ 24 h |
| Caché de última posición (Valkey) | ≤ 15 min / ≤ 8 h | No aplica (reconstruible) |
| Almacén de objetos (S3) | ≤ 1 h / ≤ 4 h | 0 / ≤ 15 min |

La guía de AWS sobre recuperación ante desastres ordena las estrategias de menor a mayor costo y de mayor a menor RTO/RPO: backup/restore, pilot light, warm standby y multi-sitio activo-activo (Amazon Web Services [AWS], s. f.-b). Para la pérdida de un centro de datos, una carga ya diseñada para alta disponibilidad puede requerir solo backup/restore, mientras que el desastre regional justifica estrategias más costosas solo si el negocio o la regulación lo exigen. El presupuesto objetivo es ≤ USD 700/mes (C8) y la solución debe ser implementable en las Tareas 2 y 3 con herramientas de código abierto o capa gratuita.

## Alternativas consideradas

1. **Backup/restore puro** (sin réplica intra-región). Ventajas: costo mínimo. Desventajas: ante una falla de AZ el RTO serían horas, lo que incumple el SLO-1 de 99,9 % (43 min de presupuesto mensual).
2. **Multi-AZ en la región primaria + backup/restore interregional continuo** (seleccionada). Ventajas: cubre el escenario probable con conmutación automática en segundos y el regional con costo marginal (almacenamiento replicado); es implementable con Patroni, pgBackRest y replicación entre regiones (CRR) de S3. Desventajas: el RTO regional es de horas y depende de que la infraestructura como código (IaC) y los runbooks estén probados.
3. **Pilot light en us-east-2** (réplica de BD viva y cómputo apagado). Ventajas: RTO regional de decenas de minutos. Desventajas: duplica el costo de la capa de datos (una segunda instancia de PostgreSQL siempre encendida), añade complejidad de replicación entre regiones y el negocio no exige un RTO regional menor a 4 h.
4. **Warm standby o activo-activo multirregión**. Ventajas: RTO de minutos o casi cero. Desventajas: costo de 1,6 a 2 veces y escritura multirregión (conflictos) innecesaria para el caso. Se descarta.

## Decisión

Adoptaremos **alta disponibilidad multi-AZ (2 AZ) en us-east-1** para los componentes críticos y **backup/restore interregional continuo hacia us-east-2** para el desastre regional, con esta estrategia por servicio:

| Servicio / almacén | Falla de AZ | Desastre regional |
|---|---|---|
| API Core + BD transaccional | Activo-pasivo: primario + réplica en espera (Patroni, etcd de 3 miembros), conmutación automática | Backup/restore: respaldo base diario + archivo continuo de WAL (pgBackRest) en S3 con CRR; recuperación PITR desde IaC |
| Servicio de rastreo + BD de rastreo | Servicio en 2 AZ; BD en un nodo (SPOF aceptado hasta T3; la app guarda 24 h de posiciones) | Backup/restore (WAL archivado; se aceptan 24 h de pérdida del histórico) |
| Worker de facturación + SQS | 2 consumidores en 2 AZ; SQS multi-AZ gestionado | Redespliegue por IaC; los mensajes en vuelo se regeneran desde el outbox |
| Almacén de objetos (S3) | Redundante por diseño del servicio | CRR a us-east-2 con versionado; Object Lock en ambos *buckets* |
| Portal web | CloudFront + S3 | Grupo de orígenes de CloudFront con *failover* al *bucket* réplica (warm, costo casi nulo) |

## Consecuencias

- (+) Se cumplen los RTO/RPO de falla de AZ con conmutación automática (< 60 s esperado) y el SLO-1 queda protegido.
- (+) El costo de la recuperación regional se limita al almacenamiento y la transferencia de los respaldos.
- (+) La estrategia se implementa por capas: redundancia de cómputo y red en la Tarea 2, y réplica de datos con WAL a S3 en la Tarea 3.
- (−) La replicación asíncrona puede perder hasta 1 min de transacciones en una conmutación (RPO > 0). Se aceptó frente a la replicación síncrona, que con dos nodos bloquearía las escrituras si cae la réplica.
- (−) El RTO regional de 4 h depende de IaC y de runbooks ensayados; mientras no se prueben, el objetivo no está demostrado (riesgo R-04, HRI).
- (−) Las BD de rastreo y la caché siguen como SPOF hasta las Tareas 2 y 3 (riesgos R-01 y R-02).

## Cumplimiento

- **Función de aptitud de replicación**: alerta si `pg_stat_replication.replay_lag` > 30 s o si la antigüedad del último WAL archivado > 5 min.
- **Prueba de caos (Tarea 3)**: terminar el nodo primario de PostgreSQL bajo carga (k6). Criterio: conmutación ≤ 60 s y ninguna transacción confirmada perdida más allá del RPO.
- **Simulacro de restauración (mensual)**: PITR desde S3 de us-east-2 en un entorno aislado, midiendo RTO y RPO reales y registrándolos en el repositorio.
- **Revisión trimestral** de los objetivos con el negocio; si se exige un RTO regional < 4 h, este ADR se reemplaza por uno de pilot light.
