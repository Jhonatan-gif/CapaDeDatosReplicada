#!/bin/bash
# Prepara certificados, directorios y secretos; luego arranca Patroni como 'postgres'.
set -euo pipefail

# 1. Certificados TLS con permisos que PostgreSQL acepta (clave 0600, dueño postgres)
install -d -o postgres -g postgres -m 0700 /etc/ssl/pg
install -o postgres -g postgres -m 0644 /tls-src/ca.crt     /etc/ssl/pg/ca.crt
install -o postgres -g postgres -m 0644 /tls-src/server.crt /etc/ssl/pg/server.crt
install -o postgres -g postgres -m 0600 /tls-src/server.key /etc/ssl/pg/server.key

# 2. Directorios de datos, spool del archivado asíncrono y logs de pgBackRest
install -d -o postgres -g postgres -m 0700 /var/lib/postgresql/data
install -d -o postgres -g postgres -m 0750 /var/spool/pgbackrest /var/log/pgbackrest
chown postgres:postgres /var/lib/postgresql/data

# 3. Secretos de pgBackRest para cron (cron no hereda el entorno del contenedor).
#    Vienen de variables de entorno (data/.env), nunca del repositorio Git.
umask 077
SECRETOS=/run/pgbackrest-secretos.env
: > "$SECRETOS"
for v in PGBACKREST_REPO1_S3_KEY PGBACKREST_REPO1_S3_KEY_SECRET PGBACKREST_REPO1_CIPHER_PASS \
         PGBACKREST_REPO2_S3_KEY PGBACKREST_REPO2_S3_KEY_SECRET PGBACKREST_REPO2_CIPHER_PASS; do
  [ -n "${!v:-}" ] || continue
  printf 'export %s=%q\n' "$v" "${!v}" >> "$SECRETOS"
done
chown postgres:postgres "$SECRETOS"
umask 022

case "${ROL:-patroni}" in
  patroni)
    cron                                            # respaldos diferenciales programados
    exec gosu postgres patroni /etc/patroni/patroni.yml ;;
  expiracion)                                       # Tarea 4: expira repo2 con la cuenta que SÍ puede borrar
    exec gosu postgres pgbackrest --stanza=logiandes --repo=2 --log-level-console=info expire ;;
  restauracion)
    exec gosu postgres sleep infinity ;;            # PITR: se maneja con docker exec
  *) echo "ROL desconocido: $ROL" >&2; exit 1 ;;
esac
