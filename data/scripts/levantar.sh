#!/usr/bin/env bash
# Puesta en marcha completa desde cero.
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."

scripts/generar-secretos.sh
docker compose --profile setup run --rm tls-init
docker compose build
docker compose up -d etcd1 etcd2 etcd3 minio
docker compose up minio-init            # crea bucket y usuario (termina solo)
docker compose up -d pg1 pg2 pg3 haproxy cliente
scripts/inicializar.sh
scripts/verificar-acceso.sh
echo
echo "Clúster listo. Estadísticas de HAProxy: http://127.0.0.1:7000"
echo "Siguiente: scripts/experimento-failover.sh async && scripts/experimento-failover.sh sync && scripts/experimento-pitr.sh"
