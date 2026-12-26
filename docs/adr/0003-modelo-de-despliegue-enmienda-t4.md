# ADR 0003 · Modelo de despliegue · Enmienda de la Tarea 4

- **Estado:** Aceptada (enmienda al ADR-0003 de la Tarea 1, cuyo texto completo está en el informe de la Tarea 1)
- **Fecha:** 2026-12-26
- **Origen:** ADR-0005 (residencia de datos y custodia de claves)

El enunciado de la Tarea 4 exige que la decisión de residencia sea coherente con el ADR de modelo de despliegue y que, si cambia, se actualicen ambos. Esta enmienda deja constancia de qué cambia y qué no.

## Lo que se mantiene

- Región principal **AWS us-east-1** en 2 zonas de disponibilidad y **us-east-2** para recuperación ante desastres regional.
- DPA con el proveedor, TLS ≥ 1.2 en tránsito y cifrado en reposo obligatorio.
- Comprobantes electrónicos con retención de 7 años y Object Lock en modo *compliance*.
- El laboratorio reproduce el despliegue con Docker Compose y MinIO como sustituto de S3.

## Lo que cambia

| Aspecto | ADR-0003 (Tarea 1) | Desde la Tarea 4 |
|---|---|---|
| Custodio de las claves del almacenamiento de objetos | AWS KMS (clave raíz gestionada por el proveedor) | **HashiCorp Vault + KES operados por LogiAndes**. Clave raíz sellada con Shamir 3 de 5, fragmentos custodiados en Ecuador (ADR-0005) |
| Claves por dominio | No especificado | Una clave KMS por bucket: `clave-documentos(-N)`, `clave-evidencias`, `clave-respaldos` |
| Respaldos de PostgreSQL | Bucket en S3 us-east-1 | `pg-backups` (repo2) en us-east-1 + `repo3` en us-east-2, con cifrado del repositorio pgBackRest **y** SSE-KMS |
| Componentes nuevos | — | Clúster Vault (3 nodos Raft en 3 AZ en producción) y KES (sin estado, 2+ instancias) en la subred de datos; instantáneas de Vault en us-east-2 y fuera de línea en Ecuador |
| Costo adicional estimado | — | 3 instancias pequeñas para Vault/KES. Se mantiene dentro de USD 700/mes |

## Motivo

Con AWS KMS, el proveedor tiene acceso técnico a la clave raíz. Con Vault, ninguna parte puede descifrar los objetos sin los fragmentos que custodia LogiAndes. Esto refuerza las garantías de la transferencia internacional (LOPDP) sin mover los datos de región.
