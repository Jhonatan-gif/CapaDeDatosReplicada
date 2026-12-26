# KES (Key Encryption Service de MinIO) compilado desde el código fuente oficial.
# Las imágenes minio/kes dejaron de publicarse en Docker Hub en 2025; la de quay.io es de 2023.
FROM golang:1.24-alpine AS build
ARG KES_VERSION=2025-03-12T09-35-18Z
RUN apk add --no-cache git \
 && git clone --depth 1 --branch "${KES_VERSION}" https://github.com/minio/kes.git /src
WORKDIR /src
RUN CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /out/kes ./cmd/kes

FROM alpine:3.20
RUN apk add --no-cache ca-certificates su-exec \
 && adduser -D -H -u 7373 kes
COPY --from=build /out/kes /usr/local/bin/kes
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh
# Arranca como root solo para leer los Docker secrets; entrypoint.sh baja al usuario "kes" con su-exec.
EXPOSE 7373
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
