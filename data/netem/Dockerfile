# Utilidad para inyectar latencia de red (tc netem) en el namespace de red de un nodo.
# Se usa como sidecar: docker run --rm --network container:pgN --cap-add NET_ADMIN logiandes/netem ...
FROM alpine:3.20
RUN apk add --no-cache iproute2-tc
ENTRYPOINT ["tc"]
