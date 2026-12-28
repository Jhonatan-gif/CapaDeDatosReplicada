# Resultados de la Tarea 4 · almacenamiento de objetos seguro y gestión de claves

Fecha de las pruebas: 2026-12-26 · Entorno: Docker Desktop (8 vCPU), MinIO RELEASE 2025-04-22, KES 2025-03-12, Vault 1.18.5, pgBackRest 2.60.2.
Todas las cifras salen de `storage/evidencias/` y se reproducen con `storage/scripts/prueba-*.sh`.

## Tabla 1. Requisitos del enunciado frente a lo demostrado

| Requisito | Resultado | Evidencia |
|---|---|---|
| ≥ 4 unidades en modo distribuido | 4 nodos × 1 unidad, 1 conjunto de borrado de 4, `EC:2` | `paso1-cluster-tls/01`, `02` |
| TLS en todas las comunicaciones | TLS 1.3 (`TLS_AES_128_GCM_SHA256`) verificado contra la CA propia en los 4 nodos; HTTP en claro → 400; KES rechaza clientes sin certificado (alerta 116 *certificate required*); Vault solo TLS y sin ruta desde MinIO | `04`, `05`, `06`, `07` |
| Tolerancia a 1 unidad caída | Lectura con sha256 idéntico y escritura de 1 MiB aceptada con minio4 detenido | `paso1-tolerancia/01` |
| Tolerancia a 2 unidades caídas | Lectura correcta; escritura rechazada (`Resource requested is unwritable`), como predice EC:2 (quórum de escritura = 3) | `02` |
| Recuperación | Al volver los nodos, las 4 unidades tienen los fragmentos del objeto escrito durante la falla; `heal` en verde | `03`, `04` |
| Buckets con versionado | `pg-backups`, `documentos`, `evidencias` (versionado en los 3) | `paso2-acceso/03` |
| Cuotas | 100 / 250 / 600 GiB según el volumen estimado (ADR-0005). Prueba con 1 MiB: rechazo a los 32 s con 1,2 MiB escritos | `04-cuota.txt` |
| Mínimo privilegio | 5 cuentas × 3 buckets × 4 operaciones: **15/15 combinaciones como se esperaba**; operaciones de administración denegadas a las cuentas de servicio | `01`, `02` |
| La cuenta de respaldos no puede borrar | `mc rm` → Access Denied; `pgbackrest expire` → 403; borrar una versión → Access Denied | `paso2-acceso/02`, `paso4-respaldos/05` |
| SSE-KMS con claves en Vault | `Encryption: SSE-KMS (arn:aws:kms:clave-documentos)`; la clave se guarda en Vault como `vault:v1:…` (envuelta por Transit); 0 apariciones del texto en disco frente a 200 sin cifrar | `paso3-cifrado-rotacion/01-03` |
| Rotación sin pérdida de acceso | Lo nuevo usa `clave-documentos-2` y lo anterior se lee con `clave-documentos` (sha256 idéntico) | `04-rotacion.txt` |
| Re-cifrado y retiro | La versión actual pasa a la clave 2 y la no actual sigue en la 1. Retiro prematuro → versión ilegible; instantánea de Vault → recuperada; inventario + purga → retiro correcto | `05` a `08` |
| Desellado documentado | Reinicio → sellado → lectura y escritura fallan → custodios 2, 4 y 5 → servicio restablecido | `paso3-desellado/` y `docs/runbooks/gestion-de-claves.md` |
| pgBackRest en `pg-backups` | repo2: respaldo completo en 13,6 s (39,6 MB → 5,2 MB) con la cuenta sin borrado | `paso4-respaldos/02` |
| `pgbackrest verify` | 1 280/1 280 archivos y 6/6 segmentos WAL válidos | `03-verify.txt` |
| Restauración de prueba | Desde repo2, en la red aislada: 10,7 s hasta la promoción; 100 000 filas y md5 idéntico al origen | `06`, `resultados.json` |

## Análisis de las diferencias y hallazgos

1. **La política del ejemplo del enunciado rompe el respaldo, no solo la retención.** Con solo Get/Put/List, pgBackRest 2.60 copió los 1 280 archivos y luego abortó con `403` al borrar el marcador `backup/logiandes/latest` (`paso4-intento-politica-del-enunciado`). El respaldo quedó en el bucket pero fuera de `backup.info`, es decir, inutilizable para restaurar. Se resolvió con un `DeleteObject` limitado a esa única clave, más un *deny* explícito a `DeleteObjectVersion`.
2. **Con versionado, lo que hay que proteger es `DeleteObjectVersion`.** Un `DeleteObject` solo agrega un marcador. Ninguna cuenta de pgBackRest puede borrar versiones. La expiración la hace `svc-pgbackrest-expira` desde un contenedor aparte (`pg-expira`), y la regla ILM purga lo expirado a los 7 días. Tras expirar 1 respaldo completo quedaron 1 289 marcadores de borrado recuperables. Un atacante con las credenciales de respaldo no puede destruir el histórico.
3. **El re-cifrado no elimina la clave vieja del bucket.** Copiar un objeto sobre sí mismo crea una versión nueva; la anterior sigue cifrada con la clave original. Por eso el retiro exige un inventario de versiones. Con Object Lock de 7 años, la clave anterior de `documentos` se conserva sin uso para cifrar.
4. **KES no sobrevive a un Vault sellado al arrancar.** El login AppRole recibe 503 y el proceso termina. El orden de arranque queda fijado en `levantar.sh` y en el runbook: Vault, desellar, KES, MinIO.
5. **La cuota de MinIO se aplica con retraso.** Depende del escáner de uso: en dos pruebas empezó a rechazar a los 32 y 47 s, con 1,2× y 2,3× el límite. Se dimensiona con margen y se alerta al 80 %.
6. **Ejecutar dos veces la configuración revertía la rotación** (la primera versión de `configurar-minio.sh` volvía a fijar `clave-documentos`). Se corrigió: el script solo asigna la clave si el bucket aún no tiene cifrado. Se detectó al probar que el arranque es idempotente.
7. **Lo que el laboratorio no mide:** la latencia real hacia us-east-1 (≈ 100 ms, Tarea 1), la réplica entre regiones ni Vault en 3 nodos. Todo corre en un solo host.

## Actualización de la revisión Well-Architected

| ID | Riesgo | Estado tras la Tarea 4 | Evidencia / pendiente |
|---|---|---|---|
| R-23 | HRI · Repositorio de respaldos en MinIO de un solo nodo | **Cerrado en el laboratorio** | repo2 en MinIO distribuido EC:2 con `verify` y restauración probados. Pendiente: repo3 en us-east-2 (ADR-0005) |
| R-09 | HRI · Secretos sin gestor | **Parcialmente cerrado** | Claves KMS en Vault, credenciales de MinIO y KES como Docker secrets, nada en Git. Pendiente: llevar `repo*-cipher-pass` y las credenciales S3 de pgBackRest a Vault (hoy en `data/.env`) |
| R-08 | HRI · Datos personales sin protección | **Mitigado** | Inventario y residencia (ADR-0005), SSE-KMS por dominio, mínimo privilegio, retención por ILM |
| R-04 | HRI · Restauración nunca probada | Avanza | Restauración desde el nuevo repositorio y recuperación de claves probadas. Pendiente: simulacro en AWS |
| R-20, R-22, R-24, R-01, R-14 | (capa de datos) | **Sin cambios: se reprograman para la T5** | Fuera del alcance de esta tarea (almacenamiento de objetos) |

**Riesgos nuevos**

| ID | Pilar | Hallazgo | Severidad | Acción | Tarea |
|---|---|---|---|---|---|
| R-25 | Seguridad | MinIO/KES comunitarios sin parches futuros (ADR-0005b; 0006 en entregable-4 y 0007 en entregable-5) | MRI | Vigilar avisos de seguridad; evaluar S3 + KES o licencia comercial antes de producción | PF |
| R-26 | Fiabilidad | Vault en un solo nodo: su sellado o pérdida deja inaccesibles todos los objetos | HRI | 3 nodos Raft en 3 AZ; instantánea diaria en us-east-2 y en Ecuador; simulacro de desellado trimestral | T5 / PF |
| R-27 | Excelencia operativa | El token raíz de Vault se conserva en el laboratorio | MRI | Revocarlo tras la configuración y usar `operator generate-root` solo en emergencias | PF |
| R-28 | Fiabilidad | La cuota se aplica con retraso (sobrepaso de hasta 2,3× en la prueba) | LRI | Alerta al 80 % de la cuota y margen en el dimensionamiento | T6 |
