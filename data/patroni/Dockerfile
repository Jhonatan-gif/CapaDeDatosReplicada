# Imagen de nodo de datos: PostgreSQL 16 + Patroni 4 (etcd3) + pgBackRest
FROM postgres:16-bookworm

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      pgbackrest python3 python3-venv cron curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# Patroni >= 4.0 es necesario para synchronous_mode: quorum (ANY n)
RUN python3 -m venv /opt/patroni \
 && /opt/patroni/bin/pip install --no-cache-dir "patroni[etcd3,psycopg3]>=4.0,<5"
ENV PATH=/opt/patroni/bin:$PATH

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY respaldo-si-primario.sh /usr/local/bin/respaldo-si-primario.sh
COPY pgbackrest.cron /etc/cron.d/pgbackrest
RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/respaldo-si-primario.sh \
 && chmod 0644 /etc/cron.d/pgbackrest

EXPOSE 5432 8008
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
