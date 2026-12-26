# Capa de datos replicada y tolerante a fallos · Tarea 3 (Entregable 3)

## Ruta elegida: **Ruta A · Patroni + etcd (3 nodos)**

Elegimos la Ruta A porque reproduce la arquitectura de referencia de la Figura 1 (HAProxy + API REST de Patroni) y porque las mismas configuraciones (`patroni.yml`, `pgbackrest.conf`, `haproxy.cfg`) se pueden llevar sin cambios a las VM de la subred de datos de la Tarea 2. Para poder medir de forma repetible y sin costo de nube, cada VM se emula con un contenedor Docker que tiene IP fija en el mismo direccionamiento de la Tarea 2.

| Componente | Nodo(s) | IP | Red |
|---|---|---|---|
| etcd ×3 (DCS, bloqueo de líder) | etcd1-3 | 10.0.21.11-13 | datos |
| PostgreSQL 16 + Patroni 4 + pgBackRest | pg1, pg2, pg3 | 10.0.21.21-23 | datos |
| HAProxy rw **:5432** / ro **:5433** | haproxy | 10.0.21.10 · 10.0.11.10 | datos + app |
| MinIO (S3 provisional, TLS) | minio | 10.0.21.30 · 10.0.29.30 | datos + restauración |
| Cliente / generador de carga | cliente | 10.0.11.20 | app |
| Restauración PITR aislada | pg-restore | 10.0.29.40 | restauración |

```mermaid
flowchart LR
  subgraph APP["Subred de aplicación 10.0.11.0/24"]
    C[cliente / API]
  end
  subgraph DATOS["Subred de datos 10.0.21.0/24 (internal, sin salida)"]
    H[HAProxy<br/>rw :5432 → /primary<br/>ro :5433 → /replica]
    E[(etcd ×3)]
    P1[pg1 PRIMARIO<br/>Patroni]
    P2[pg2 réplica]
    P3[pg3 réplica]
    M[(MinIO S3<br/>logiandes-pgbackrest)]
  end
  subgraph REST["Red aislada 10.0.29.0/24"]
    R[pg-restore<br/>PITR]
  end
  C -- "TLS verify-full + SCRAM" --> H
  H --> P1
  H -.-> P2 & P3
  P1 == "streaming TLS (async o ANY 1)" ==> P2 & P3
  P1 & P2 & P3 <--> E
  P1 -- "archive-push async + backups cifrados" --> M
  M -- "restore --type=time" --> R
```

> **Paso a las VM de la Tarea 2:** cada contenedor `pgN` corresponde a una VM de la subred de datos. Las reglas de red que aquí aplica Docker (`internal: true` y la separación de redes) se implementan como reglas NSG o de grupo de seguridad: entrada a 5432/5433 solo desde 10.0.11.0/24 hacia HAProxy; 5432, 8008 y 2379-2380 solo dentro de 10.0.21.0/24.

## Decisiones de configuración

**Clúster (`patroni/patroni.yml`)**
- `ttl: 30`, `loop_wait: 10`, `retry_timeout: 10`: son los valores por defecto de Patroni. Ponen el techo teórico del RTO en unos 30-40 s, dentro del criterio de conmutación ≤ 60 s del ADR-0002 y muy por debajo del RTO de 15 min de la Tarea 1. No los bajamos para evitar conmutaciones falsas.
- `maximum_lag_on_failover: 1 MiB`: no se promueve una réplica muy atrasada, lo que limita el RPO en modo asíncrono.
- `use_pg_rewind` + `data-checksums` + `wal_log_hints`: el antiguo primario se reincorpora como réplica rebobinando su línea de tiempo en lugar de clonarse de nuevo. Si falla, `remove_data_directory_on_rewind_failure` lo reconstruye.
- `use_slots: true`: el primario no recicla WAL que una réplica aún necesita.
- El modo de replicación es configuración dinámica (en etcd) y se cambia sin reiniciar con `scripts/cambiar-modo.sh async|sync`. El modo `sync` usa `synchronous_mode: quorum` + `synchronous_node_count: 1`, es decir, `ANY 1 (pg_x, pg_y)`.
- `create_replica_methods: [pgbackrest, basebackup]`: las réplicas nuevas se construyen desde el repositorio y no cargan al primario.

**Acceso seguro**
- `ssl = on` y `ssl_min_protocol_version = TLSv1.2`, con certificados de una CA privada (`tls/generar-certs.sh`). El cliente usa `sslmode=verify-full`. HAProxy trabaja en modo TCP, así que el cifrado es de extremo a extremo.
- `password_encryption = scram-sha-256` e `initdb --auth-host=scram-sha-256`. Todas las reglas de `pg_hba` usan `hostssl … scram-sha-256`.
- `pg_hba`: la aplicación (`app_logiandes`) solo puede entrar a la BD `logiandes`, y solo desde HAProxy (10.0.21.10/32) o desde la subred de aplicación. La replicación solo se acepta desde 10.0.21.0/24. El superusuario solo entra desde los nodos (10.0.21.20/30). Las últimas reglas `host all all 0.0.0.0/0 reject` rechazan todo lo demás, incluidas las conexiones sin TLS.
- Red: los nodos PostgreSQL solo están en `red_datos` (`internal: true`), así que desde la red de aplicación únicamente se alcanza HAProxy.
- HAProxy: `/primary` y `/replica` de la API REST de Patroni con `inter 1s fall 2` y `on-marked-down shutdown-sessions`. El antiguo primario sale del balanceo en unos 2 s y sus sesiones se cortan para que el cliente reconecte.

**Respaldo continuo (`pgbackrest/pgbackrest.conf`)**
- Repositorio S3 (MinIO con TLS y CA verificada) y usuario de mínimo privilegio limitado al bucket (`minio/politica-pgbackrest.json`).
- `repo1-cipher-type=aes-256-cbc`: los respaldos y el WAL se cifran antes de salir del nodo.
- `archive-async=y` con spool local: el archivado no bloquea al primario. `archive_timeout = 60 s` garantiza que, aun sin tráfico, se archiva al menos un segmento por minuto (RPO ≤ 1 min ante desastre).
- Retención: 2 completos y 7 diferenciales. El WAL anterior al completo más antiguo se poda automáticamente.
- Programación: completo los domingos y diferencial de lunes a sábado a las 02:00 (`patroni/pgbackrest.cron`), instalado en los 3 nodos. `respaldo-si-primario.sh` solo actúa en el líder.
- **Secretos fuera de Git:** las claves S3 y la de cifrado llegan como variables `PGBACKREST_*` desde `data/.env` (en `.gitignore`). En la Tarea 4 pasarán a Vault.

## Puesta en marcha

Requisitos: Docker Desktop encendido y Git Bash (o Linux/macOS).

```bash
cd data
scripts/levantar.sh             # secretos, certificados, imágenes, clúster, stanza, respaldo completo, pruebas de acceso
scripts/estado.sh               # evidencia: patronictl list + pgbackrest info
```

## Experimentos

```bash
scripts/experimento-failover.sh async     # Paso 3, modo asíncrono
scripts/experimento-failover.sh sync      # Paso 3, modo síncrono (quórum ANY 1)
scripts/experimento-pitr.sh               # Paso 4, borrado accidental + PITR
docker exec cliente python /trabajo/scripts/carga/tabla_comparacion.py   # Paso 5, Tabla 1
```

Cómo se mide (reproducible):
- **RTO de failover** = instante de la primera escritura confirmada por el nuevo primario − instante del `kill -9`. Ambos instantes salen del reloj del contenedor cliente, el mismo que usa el generador.
- **RPO de failover** = ids confirmados al cliente (`ok=1` en `carga.csv`) que no existen en el nuevo primario. Se compara el *conjunto* de ids: el generador no reutiliza ids tras un error, así que la fórmula `ULTIMO_ACK − count(*)` del enunciado contaría como pérdidas los intentos fallidos. Aun así se guarda `ultimo_ack.txt`.
- **p95** = percentil 95 de la latencia de `INSERT` + `COMMIT` en régimen estable, antes de la caída.
- **RTO de PITR** = desde que empieza `pgbackrest restore` hasta que la instancia restaurada sale de recuperación (`pg_is_in_recovery() = f`). Se desglosa en copia y en reproducción del WAL.
- **RPO de PITR** = tiempo entre el objetivo de restauración y el error, más las transacciones perdidas según la huella de control (conteo + md5 ordenado de `pedidos`).

Variables de ajuste: `DURACION`, `T_CAIDA`, `TASA` (failover) y `FILAS` (PITR). Por ejemplo: `TASA=100 scripts/experimento-failover.sh async`.

### Emular réplicas en otra AZ o región

En un PC local la red entre réplicas tiene latencia de microsegundos, así que en modo asíncrono el RPO sale **0** (medido). Para hacer visible la ventana de pérdida, `RETARDO_MS` inyecta latencia con `tc netem` solo en el tráfico primario → réplicas, desde un contenedor auxiliar que comparte la red del primario:

```bash
docker build -t logiandes/netem:1.0 netem/
RETARDO_MS=100 scripts/experimento-failover.sh async
RETARDO_MS=100 scripts/experimento-failover.sh sync
```

En ese modo la caída emula un corte de energía: se descarta el WAL en vuelo hacia las réplicas y se mata PostgreSQL en el mismo instante. Un `docker kill` simple deja salir los paquetes en cola y oculta la pérdida (ver `evidencias/descartado-*`).

### Resultados (2026-12-02)

| Escenario | RTO | Escrituras confirmadas perdidas | p95 |
|---|---|---|---|
| Asíncrono · LAN | 31,0 s | 0 | 5,9 ms |
| Síncrono ANY 1 · LAN | 25,8 s | 0 | 10,1 ms |
| Asíncrono · réplicas a 100 ms | 28,9 s | 5 (0,1 s) | 6,2 ms |
| Síncrono ANY 1 · réplicas a 100 ms | 29,0 s | 0 | 117,0 ms |
| PITR 50 mil / 2 M de filas | 8,9 s / 12,7 s | 0 (datos verificados con md5) | — |

Análisis completo: [docs/resultados-tarea3.md](../docs/resultados-tarea3.md). Decisión: [ADR 0004](../docs/adr/0004-modo-de-replicacion.md).

> MinIO: las imágenes `minio/minio` dejaron de publicarse en Docker Hub, así que se usa `bitnamilegacy/minio` (binario oficial de MinIO, RELEASE 2025-04-22).

## Estructura

```
data/
├── docker-compose.yml          topología (redes de la Tarea 2)
├── .env.example                plantilla de secretos (.env NO se versiona)
├── patroni/                    Dockerfile, patroni.yml, entrypoint, cron de respaldos
├── pgbackrest/pgbackrest.conf  sin secretos
├── haproxy/haproxy.cfg         rw :5432 / ro :5433
├── minio/                      bucket + política de mínimo privilegio
├── tls/generar-certs.sh        CA y certificados (salida en tls/generados/, ignorada)
├── cliente/Dockerfile          cliente en la red de aplicación
├── sql/esquema.sql
├── scripts/                    levantar, inicializar, verificar-acceso, estado,
│   │                           cambiar-modo, experimento-failover, experimento-pitr
│   └── carga/                  generador_carga.py, analizar_failover.py, tabla_comparacion.py
└── evidencias/                 salidas de los scripts (se versionan)
```

## Tarea 4 · segundo repositorio de respaldos (repo2)

Desde la Tarea 4, pgBackRest archiva el WAL y respalda también en **repo2**: el bucket `pg-backups` del MinIO distribuido (`storage/`), por TLS (`s3.logiandes.local`, CA en `/etc/ssl/almacen`), con cifrado del repositorio (`repo2-cipher-pass`) y SSE-KMS (`clave-respaldos`). repo1 (MinIO de un nodo) se mantiene durante la transición.

- Credenciales: `storage/scripts/conectar-pgbackrest.sh` las escribe en `data/.env`. La cuenta `svc-pgbackrest` **no puede borrar**.
- Respaldo en repo2: `pgbackrest --stanza=logiandes --repo=2 --type=full --no-expire-auto backup` (el cron lo hace después de repo1).
- Expiración de repo2: `docker compose --profile expira run --rm pg-expira`, con la cuenta `svc-pgbackrest-expira` y una configuración que solo conoce repo2 (`pgbackrest/pgbackrest-expira.conf`).
- Prueba completa (respaldo, `verify`, expiración y restauración): `bash storage/scripts/prueba-respaldos.sh`.
