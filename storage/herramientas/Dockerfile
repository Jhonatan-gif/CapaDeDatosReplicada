# Estación de operador del almacenamiento (mc + vault + kes + openssl).
# Se usa para generar la CA, inicializar/desellar Vault, administrar MinIO y ejecutar las pruebas.
# No contiene secretos: los lee en tiempo de ejecución de /secretos (montado desde storage/.secretos).
FROM hashicorp/vault:1.18 AS vault
FROM bitnamilegacy/minio-client:2025.4.16 AS mc
FROM logiandes/kes:2025-03-12 AS kes

FROM alpine:3.20
RUN apk add --no-cache bash openssl curl jq coreutils
COPY --from=vault /bin/vault /usr/local/bin/vault
COPY --from=mc /opt/bitnami/minio-client/bin/mc /usr/local/bin/mc
COPY --from=kes /usr/local/bin/kes /usr/local/bin/kes
ENV VAULT_ADDR=https://vault.claves.logiandes.local:8200 \
    VAULT_CACERT=/tls/ca.crt \
    KES_SERVER=https://kes.almacen.logiandes.local:7373
WORKDIR /root
CMD ["sleep", "infinity"]
