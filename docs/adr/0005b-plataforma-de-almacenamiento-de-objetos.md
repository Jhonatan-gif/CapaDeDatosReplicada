# ADR 0005b · Plataforma y versiones del almacenamiento de objetos y del KMS

> **Nota de numeración:** este ADR se registró en la Tarea 4 como 0006 (etiqueta `entregable-4`), en la Tarea 5 pasó a 0007 (etiqueta `entregable-5`) y en la Tarea 6 pasa a **0005b**, porque los enunciados reservan 0006 (SAGA) y 0007 (malla de servicios). Desde ahora los números sin sufijo son los que pide el curso y los ADR complementarios llevan letra (0005b complementa al 0005). El contenido no cambió.

- **Estado:** Aceptado
- **Fecha:** 2026-12-26
- **Relacionado con:** ADR-0003 (modelo de despliegue y su enmienda), ADR-0005 (residencia), riesgo R-23 de la Tarea 3

## Contexto

Durante 2025 MinIO restringió su edición comunitaria: dejó de publicar imágenes en Docker Hub (`minio/minio`, `minio/mc`, `minio/kes`), retiró funciones de la consola web y concentró las versiones nuevas en su producto comercial. El enunciado pide confirmar la versión recomendada en la Guía 4 o justificar una alternativa compatible con S3 (Garage, SeaweedFS, Ceph RGW).

Lo que se verificó en el laboratorio el 2026-12-26:

| Componente | Fuente probada | Resultado |
|---|---|---|
| MinIO servidor | `minio/minio` (Docker Hub), `quay.io/minio/minio` | No disponible o sin acceso |
| MinIO servidor | `bitnamilegacy/minio:2025.4.22` (binario oficial `minio` RELEASE 2025-04-22) | Disponible. Modo distribuido, SSE-KMS con KES, cuotas, ILM, IAM y `mc admin` completos |
| Cliente `mc` | `bitnamilegacy/minio-client:2025.4.16` | Disponible |
| KES | `minio/kes`, `bitnamilegacy/kes`, `ghcr.io/minio/kes` | No disponibles |
| KES | `quay.io/minio/kes:latest` | Disponible, pero es de 2023-07-26 |
| KES | Código fuente oficial, etiqueta `2025-03-12T09-35-18Z`, compilado con Go 1.24 (`storage/kes/Dockerfile`) | Compila y funciona con Vault (AppRole + KV + Transit) |
| Vault | `hashicorp/vault:1.18` (1.18.5) | Disponible |

## Alternativas consideradas

1. **MinIO RELEASE 2025-04-22 + KES 2025-03-12 compilado desde el código fuente (elegida).** Cumple todos los requisitos tal como los formula el enunciado: KES, `mc admin kms key create`, `mc encrypt set sse-kms`, EC:2. Es la última versión comunitaria con todas esas funciones y la única forma de usar KES reciente.
2. **Garage.** Ligero y fácil de operar en varias sedes, pero no tiene SSE-KMS con un KMS externo (solo SSE-C), ni cuotas por bucket equivalentes, ni políticas IAM con la granularidad de S3. No cumple el paso 3.
3. **SeaweedFS.** Tiene S3, cifrado y replicación, pero la integración con Vault y las políticas por cuenta exigirían componentes adicionales. La codificación de borrado se aplica a volúmenes, no a objetos.
4. **Ceph RGW.** Es el más completo (SSE-KMS con Vault, cuotas, IAM), pero requiere MON/OSD/MGR y como mínimo 3 nodos con discos dedicados. Es desproporcionado para un equipo de 4 personas y para el laboratorio.

## Decisión

- **MinIO RELEASE 2025-04-22** (binario oficial, distribuido por la imagen `bitnamilegacy/minio`), 4 nodos × 1 unidad, EC:2.
- **KES 2025-03-12T09-35-18Z** compilado desde el código fuente oficial en una compilación de varias etapas reproducible.
- **Vault 1.18** en modo servidor con almacenamiento Raft.
- Las versiones quedan fijadas por etiqueta en `storage/docker-compose.yml`, nunca `latest`.

## Consecuencias

- ⚠️ **Sin parches futuros de la edición comunitaria.** Riesgo nuevo R-25 (MRI): vigilar los avisos de seguridad de MinIO y KES, y reevaluar cada 6 meses. Para producción en AWS, la ruta natural es **Amazon S3 + KES/Vault** o MinIO con licencia comercial. Los scripts usan la API S3 estándar y `mc`, así que la migración no cambia ni las políticas JSON ni pgBackRest.
- ⚠️ La imagen de Bitnami es "legacy": se fija por etiqueta. Antes de producción debe copiarse a un registro privado (por ejemplo, Amazon ECR) para no depender de que siga publicada.
- ✅ Todos los requisitos del enunciado se cumplen con la herramienta que el propio enunciado nombra, así que la evidencia (`mc stat`, `mc admin kms`) coincide con sus ejemplos.
- 🔁 Si la Guía 4 recomienda otra versión, se cambia la etiqueta y se repiten `storage/scripts/prueba-*.sh`. Todas las pruebas son reproducibles.
