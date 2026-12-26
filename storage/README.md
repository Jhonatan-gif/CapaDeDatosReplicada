# storage/ · Almacenamiento de objetos seguro y gestión de claves (Tarea 4)

MinIO distribuido (4 nodos × 1 unidad, EC:2, TLS), KES (mTLS) y HashiCorp Vault (Raft, Shamir 3 de 5) para LogiAndes. Aloja los documentos de entrega, las evidencias y el repositorio de respaldos de PostgreSQL de la Tarea 3.

```
storage/
├── docker-compose.yml        # vault, kes, minio1-4, almacen-cli (estación del operador)
├── vault/vault.hcl           # modo servidor, Raft persistente, listener TLS
├── vault/politicas/*.hcl     # kes (KV + Transit mínimos), operador-respaldo (solo instantáneas)
├── kes/                      # Dockerfile (compila KES 2025-03-12), entrypoint.sh, config.yml sin secretos
├── minio/politicas/*.json    # IAM por servicio + auditoría de solo lectura
├── minio/ilm/*.json          # ciclo de vida por bucket
├── herramientas/Dockerfile   # mc + vault + kes + openssl para operar y probar
├── tls/generar-certs.sh      # CA propia del laboratorio y certificados (salida en tls/generados/, ignorada por Git)
├── scripts/                  # arranque, configuración y pruebas con evidencias
└── evidencias/               # salidas reales de las pruebas (sin secretos)
```

## Redes y direcciones

| Red | Subred | Miembros | Para qué |
|---|---|---|---|
| `red_almacen` (nueva, interna) | 10.0.22.0/24 | minio1-4 (.11-.14), kes (.20), cli (.50) | Tráfico entre nodos de MinIO y MinIO → KES |
| `red_claves` (nueva, interna) | 10.0.23.0/24 | kes (.20), vault (.30), cli (.50) | KES → Vault. **MinIO no ve a Vault** |
| `red_datos` (Tarea 3) | 10.0.21.0/24 | minio1-4 (.41-.44), pg1-3, pg-expira (.50) | pgBackRest → `s3.logiandes.local` |
| `red_app` (Tarea 3) | 10.0.11.0/24 | minio1-4 (.41-.44), cli (.50) | Servicios de documentos/evidencias → S3 |
| `red_restauracion` (Tarea 3) | 10.0.29.0/24 | minio1-4 (.41-.44), pg-restore | Restauración de prueba aislada |

`s3.logiandes.local` resuelve a los 4 nodos (DNS round robin). Los certificados de cada nodo incluyen ese nombre.

## Puesta en marcha

Requisitos: Docker y la capa de datos levantada (`cd data && docker compose up -d`), que crea las redes compartidas.

```bash
bash storage/scripts/levantar.sh          # idempotente: secretos, CA, Vault (init o desellado), KES, MinIO, buckets, cuentas
```

Orden interno (ver `docs/runbooks/gestion-de-claves.md`): **Vault → desellar → KES → MinIO**. KES termina si Vault está sellado al arrancar, y MinIO no puede cifrar ni descifrar sin KES.

Después de un reinicio del host: `bash storage/scripts/levantar.sh 1 3 5` (números de los custodios que aportan su fragmento).

## Secretos: dónde están y dónde NO

| Secreto | Dónde vive | Cómo llega al servicio |
|---|---|---|
| Usuario/contraseña raíz de MinIO | `storage/.secretos/minio_root_*` | Docker secrets (`MINIO_ROOT_*_FILE`), no variables visibles |
| Fragmentos de desellado y token raíz | `storage/.secretos/vault/` (laboratorio). En producción: 5 custodios, PGP, fuera de línea | Nunca en contenedores; solo `vault operator unseal` |
| `role_id`/`secret_id` de KES | `storage/.secretos/kes_vault_*` | Docker secrets; `entrypoint.sh` los exporta solo al proceso `kes` |
| Credenciales de las cuentas de servicio | `storage/.secretos/cuentas/` → `data/.env` (repo2) | Variables de entorno del servicio que las usa |
| Claves privadas TLS y de la CA | `storage/tls/generados/` | Montaje de solo lectura |
| Claves KMS | Vault (`kv/logiandes/*`, envueltas por Transit) | Nunca salen de KES/Vault en claro hacia MinIO |

`storage/.secretos/`, `storage/tls/generados/`, `*.key`, `*.pem` y `*.snap` están en `.gitignore`. `config.yml` de KES y `vault.hcl` no contienen secretos: KES resuelve `${VAR}` al arrancar.

## Buckets, cuentas y políticas

| Bucket | Versionado | Clave por defecto | Cuota | Ciclo de vida |
|---|---|---|---|---|
| `pg-backups` | Sí | `clave-respaldos` | 100 GiB | versiones no actuales: 7 días |
| `documentos` | Sí | `clave-documentos-2` (rotada desde `clave-documentos`) | 250 GiB | versiones no actuales: 90 días |
| `evidencias` | Sí | `clave-evidencias` | 600 GiB | objetos: 730 días; versiones no actuales: 30 días |

| Cuenta | Política | Permisos |
|---|---|---|
| `svc-pgbackrest` | `pgbackrest-respaldo` | Get/Put/List en `pg-backups`; Delete **solo** del marcador `…/backup/logiandes/latest`; **deny** a DeleteObjectVersion y a cambios de versionado, ciclo de vida, política o cifrado |
| `svc-pgbackrest-expira` | `pgbackrest-expiracion` | Get/Put/List/Delete en `pg-backups`; deny a DeleteObjectVersion (el borrado es solo lógico; la regla ILM purga a los 7 días) |
| `svc-documentos` | `documentos-servicio` | Get/GetVersion/Put/List en `documentos`, sin borrado |
| `svc-evidencias` | `evidencias-servicio` | Get/Put/List en `evidencias`, sin borrado |
| `auditoria` | `auditoria-lectura` | Lectura y configuración (versionado, cifrado, ciclo de vida) de los 3 buckets; sin escritura |

**Por qué la cuenta de respaldo tiene un `DeleteObject` puntual:** con la política del ejemplo del enunciado (solo Get/Put/List), pgBackRest 2.60 **no termina el respaldo**: al final borra y reescribe el marcador `latest` y recibe 403 (`evidencias/paso4-intento-politica-del-enunciado/`). Se permite solo esa clave. Como el bucket tiene versionado, incluso ese borrado deja la versión anterior.

**Retención de pgBackRest:** los respaldos en repo2 se lanzan con `--no-expire-auto`. `expire` con la cuenta de respaldo falla con 403. Lo ejecuta el contenedor `pg-expira` (`data/docker-compose.yml`, perfil `expira`), con su propia cuenta y una configuración que solo conoce repo2. Lo que expira se convierte en marcadores de borrado y la regla ILM lo elimina a los 7 días: esa es la ventana para recuperarse de un `expire` malicioso o erróneo.

## Pruebas (cada una deja su evidencia en `storage/evidencias/<prueba>-<fecha>/`)

| Script | Paso | Qué demuestra |
|---|---|---|
| `prueba-cluster-tls.sh` | 1 | 4 unidades en línea, EC:2, TLS 1.3 verificado en los 4 nodos, HTTP en claro rechazado, KES exige mTLS, Vault solo con TLS y no alcanzable desde MinIO |
| `prueba-tolerancia.sh` | 1 | 1 nodo caído: lee y escribe. 2 caídos: lee, no escribe. Recuperación y sanado en las 4 unidades |
| `prueba-acceso.sh` | 2 | Matriz de 5 cuentas × 3 buckets × LIST/GET/PUT/DELETE (15/15 como se esperaba), denegaciones literales y cuota |
| `prueba-cifrado-rotacion.sh` | 3 | SSE-KMS, ausencia de texto en claro en disco, rotación, re-cifrado, retiro prematuro, recuperación desde instantánea y retiro correcto |
| `prueba-desellado.sh` | 3 | Reinicio → sellado → sin acceso → 3 custodios → servicio restablecido |
| `prueba-respaldos.sh` | 4 | Respaldo completo en repo2, `verify`, dos capas de cifrado, expiración con cuentas separadas y restauración con huella idéntica |
