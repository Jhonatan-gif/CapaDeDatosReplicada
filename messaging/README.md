# messaging/ · Bus de eventos de LogiAndes (Tarea 5)

Clúster **RabbitMQ 4.1.8 de tres nodos** con colas de quórum, TLS en todas las comunicaciones, un usuario por servicio, DLX/DLQ y reintentos con espera por dominio. También incluye Prometheus con la alerta de mensajes en la DLQ. Todo está definido como código. Los secretos (cookie de Erlang y contraseñas) y las claves privadas **no** están en el repositorio.

```
messaging/
├── docker-compose.yml           rabbit1-3 (10.0.13.11-13) + Prometheus (10.0.13.30) en red_mensajeria 10.0.13.0/24
├── rabbitmq/
│   ├── Dockerfile               imagen oficial 4.1.8-management + envoltorio de arranque
│   ├── entrypoint-logiandes.sh  cookie y certificados desde secretos, con permisos 400/600; administrador inicial
│   ├── rabbitmq.conf            peer discovery clásico, quórum por defecto, solo listeners TLS, pause_minority
│   └── inter_node_tls.config    distribución Erlang sobre TLS con autenticación mutua
├── definiciones/
│   ├── generar_topologia.py     FUENTE de la topología (exchanges, colas, bindings, políticas)
│   ├── topologia.json           generado; se importa con rabbitmqctl import_definitions
│   └── permisos.json            usuario → configure / write / read / topic_write (sin contraseñas)
├── catalogo/
│   ├── generar_catalogo.py      FUENTE del catálogo de eventos y comandos
│   ├── CATALOGO.md              tabla generada (nombre, productor, consumidores, versión)
│   └── esquemas/*.v1.json       un JSON Schema (2020-12) por mensaje
├── prometheus/                  scrape HTTPS de los 3 nodos; reglas logiandes:dlq_mensajes y MensajesEnDLQ
├── tls/generar-certs.sh         CA propia + certificados de nodo (las claves quedan en tls/generados/, ignorado)
├── scripts/
│   ├── generar-secretos.sh      cookie, administrador y una contraseña por servicio en .secretos/ (ignorado)
│   ├── generar-certs.sh         ejecuta tls/generar-certs.sh en un contenedor con openssl
│   ├── configurar.sh            espera los 3 nodos, importa la topología y crea los usuarios (contraseña por stdin)
│   ├── prueba-cluster-tls.sh    evidencia del Paso 1
│   └── prueba-permisos.sh       19 casos de acceso permitido y denegado por usuario
└── evidencias/                  salidas de las pruebas
```

## Puesta en marcha

```bash
# requisitos: capa de datos levantada (cd data && docker compose up -d)
bash messaging/scripts/generar-secretos.sh
bash messaging/scripts/generar-certs.sh
cd messaging && docker compose up -d --build && bash scripts/configurar.sh
```

## Topología

| Elemento | Definición |
|---|---|
| `logiandes.eventos` (topic) | Eventos de dominio. Clave `<dominio>.<evento>.v<versión>`. Un servicio solo puede publicar claves de su dominio (permisos de tópico) |
| `logiandes.comandos` (direct) | Comandos del orquestador. Clave = servicio destino (`rastreo`, `facturacion`, `pedidos`) |
| `<d>.entrada` × 5 | Colas de quórum con 3 réplicas. DLX `logiandes.dlx` con clave `<d>.entrada` |
| `<d>.reintento.{5s,30s,2m}` × 15 | Colas de quórum con `x-message-ttl`. Al vencer, vuelven por `logiandes.retorno` a `<d>.entrada` |
| `<d>.dlq` × 5 | Mensajes fallidos por dominio |
| Política `logiandes-quorum` | `delivery-limit: 5`, `dead-letter-strategy: at-least-once`, `overflow: reject-publish` |
| `quorum_queue.continuous_membership_reconciliation` | Un nodo que vuelve recupera sus réplicas (objetivo 3) |

## Seguridad

- Puertos: solo **5671** (AMQPS), **15671** (gestión HTTPS), **15691** (métricas HTTPS) y **25672** (distribución Erlang con TLS mutuo). 5672, 15672 y 15692 están cerrados.
- Un usuario por servicio:
  - `configure = ^$`: ningún servicio declara ni borra topología;
  - `write`: solo sus exchanges;
  - `read`: solo su cola;
  - `topic_write`: solo su prefijo de dominio.
- No existe el usuario `guest`. El administrador solo lo usan los scripts.
- Para cambiar una contraseña: edite `.secretos/<usuario>` y ejecute `scripts/configurar.sh`.
