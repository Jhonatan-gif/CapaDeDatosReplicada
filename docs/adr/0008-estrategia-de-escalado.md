# ADR 0008 · Estrategia de escalado: HPA para la API, KEDA por cola para los consumidores

- **Estado:** Aceptado · Tarea 7 (28-12-2026)
- **Decisores:** equipo de arquitectura de LogiAndes (autor: J. Tipán)
- **Relacionado con:** ADR-0003 (modelo de despliegue), ADR-0004 (replicación de PostgreSQL), ADR-0006 (SAGA orquestada), ADR-0007 (malla Istio), Tarea 7 (`scaling/`, `load/`)

## Contexto

En la Tarea 6 los servicios de LogiAndes corren en un clúster kind de **un nodo** (8 vCPU y 9 GB compartidos con PostgreSQL, RabbitMQ, Keycloak, Prometheus y el propio k6), dentro de la malla Istio. La Tarea 7 pide ajustar la capacidad a la demanda sin romper los SLO de la Tarea 1: **p95 de escritura < 400 ms** y **errores < 0,1 %**.

Hay dos clases de carga con señales distintas:

- **API de pedidos (síncrona):** la demanda se ve en solicitudes/s y en CPU.
- **Consumidores (rastreo, facturación, notificaciones) y orquestador:** su demanda es la **longitud de su cola**. Facturación y notificaciones esperan a servicios externos simulados (SRI ~200 ms, correo ~100 ms), así que su CPU casi no sube aunque la cola crezca. La CPU no es la señal correcta para ellos.

Restricciones que acotan el máximo de réplicas:

- **Conexiones a PostgreSQL:** `max_connections = 100`, menos 3 reservadas, Keycloak (~3–10) y Patroni (~3). Quedan ≈ 84 para la aplicación. Cada réplica abre hasta `PG_POOL_MAX` conexiones: pedidos 5, orquestador 6, rastreo 4, facturación 4, notificaciones 3.
- **CPU de un solo nodo:** añadir Pods no añade núcleos. Pasado cierto punto, más réplicas reparten la misma CPU entre más procesos y proxies.

## Opciones consideradas

| | A · **HPA (CPU + sol/s) para la API y KEDA por cola para los consumidores** | B · Solo HPA por CPU para todo | C · KEDA para todo (también la API, con disparador Prometheus) |
|---|---|---|---|
| Señal de los consumidores | Longitud de cola (adelantada: la cola crece antes de que falte capacidad) | CPU (atrasada y casi plana en consumidores que esperan E/S) | Longitud de cola |
| Escalado a cero | Sí, en los consumidores que lo toleran | No (`minReplicas ≥ 1`) | Sí, pero una API a cero da arranque en frío al usuario |
| Métrica personalizada de la API | Prometheus Adapter (`custom.metrics`) | — | `external.metrics` de KEDA |
| Piezas que operar | metrics-server, Prometheus Adapter, KEDA | metrics-server | metrics-server, KEDA |
| Ajuste fino | `behavior` del HPA y del HPA que crea KEDA | `behavior` | `behavior` |

## Decisión

Se adopta la **opción A**.

### 1. API de pedidos: HPA `autoscaling/v2` (`scaling/hpa/pedidos.yaml`)

- **Métricas:**
  - CPU del **contenedor de la aplicación** (`ContainerResource`, container `pedidos`) con objetivo del **60 %**. Se excluye el sidecar de Istio porque gasta del orden de la app y distorsionaría la utilización.
  - **Solicitudes/s por Pod** (`http_requests_per_second`), con objetivo de 10 por Pod. En el ajuste 1 se probó 8 y se descartó. Prometheus Adapter la calcula desde el histograma `http_server_request_duration_seconds` que expone la app. Las sondas no cuentan.
  - El HPA toma la mayor de las dos recomendaciones.
- **Réplicas:**
  - `minReplicas: 2` (N+1: si cae un Pod, la API sigue servida);
  - `maxReplicas: 5` (5 × 5 = 25 conexiones a PostgreSQL).
- **`behavior` final:**
  - *scaleUp* sin ventana, pero **de a 1 Pod cada 30 s** (gradual);
  - *scaleDown* con ventana de 300 s y **1 Pod por minuto**.

### 2. Consumidores y orquestador: KEDA, disparador `rabbitmq` en modo `QueueLength` (`scaling/keda/`)

| Servicio | mín. | máx. | Justificación del mínimo |
|---|---|---|---|
| facturación | **0** | 4 | Sin pedidos no hay facturas. Los mensajes esperan en una cola de quórum duradera. El arranque en frío medido (~25 s hasta confirmar la SAGA) es pequeño frente al tiempo límite de la SAGA (300 s). Costo aceptado: `GET /facturas/{id}` responde 503 mientras está en cero. |
| notificaciones | **0** | 4 | Solo consume eventos, no tiene API. Un correo con ~25 s de retraso tras un periodo inactivo es aceptable. |
| rastreo | **1** | 3 | **No escala a cero.** Atiende la consulta **síncrona** `GET /seguimiento` del portal y es el **primer paso de la SAGA** (reserva y compensación de vehículo). Un arranque en frío se vería en la latencia del usuario y retrasaría todas las SAGA. |
| orquestador | **2** | 3 | Coordina todas las SAGA y vigila sus tiempos límite (N+1). Se añadió en el ajuste, porque fue el cuello de botella con 2 réplicas fijas. |

- **Objetivo:** 20 mensajes por réplica, contando **listos + entregados sin confirmar** (`excludeUnacknowledged: false`). Con prefetch 10 × 2 canales, 20 es lo que una réplica tiene en vuelo a plena capacidad.
- **Facturación y notificaciones:** `pollingInterval` de 5 s y `cooldownPeriod` de 300 s.
- **Bajada:** ventana de 180 s y 1 Pod cada 30 s.
- **Credenciales:**
  - `TriggerAuthentication` → Secret `keda-rabbitmq`, creado por script desde `messaging/.secretos/` y nunca en Git;
  - usuario `svc-keda` con etiqueta `monitoring` y permisos `^$`: lee la API de gestión con TLS verificado contra la CA del laboratorio, pero no puede consumir ni publicar.

### 3. Recursos y sondas (Paso 1, `k8s/base/dimensionamiento.json`)

- **Requests de CPU:** el p95 observado por Pod en la carga moderada (15 sol/s, 6 min, réplicas fijas), redondeado hacia arriba. A pedidos se le dio margen (150m) para que el HPA al 60 % no escale con la carga media.
- **Memoria:**
  - request de 64 Mi (≈ 1,3 × el máximo observado de 34–48 MiB);
  - límite de 256 Mi;
  - límite de CPU de 1 núcleo, el techo de un proceso Python por el GIL.
- **Sondas:**
  - `startupProbe` `/salud` (hasta 60 s);
  - `readinessProbe` `/listo`: PostgreSQL responde y, si el servicio consume, hay consumidores conectados. Un **pool ocupado no cuenta como fallo**; ver Consecuencias;
  - `livenessProbe` `/salud`, solo el proceso: no depende de servicios externos.
- **Réplicas:** los Deployments autoescalados no declaran `replicas`.
- **Proxy:** `concurrency: 2` en el sidecar. Envoy abría 8 hilos por Pod, uno por núcleo visible.

## Ajuste (Paso 5): qué cambió y por qué

| Parámetro | Antes | Después | Motivo medido |
|---|---|---|---|
| KEDA `excludeUnacknowledged` | `true` (solo listos) | `false` (listos + en proceso) | Con prefetch, los consumidores se llevan la cola a memoria y «listos» marca 0 aunque haya trabajo. KEDA desactivaba (N → 0) y reactivaba facturación y notificaciones cada 1–2 min: **5–7 activaciones y 5–7 desactivaciones por corrida**. |
| KEDA `cooldownPeriod` / `pollingInterval` | 120 s / 10 s | 300 s / 5 s | No desactivar entre ráfagas y arrancar en frío ~5 s antes. |
| KEDA bajada | 100 % cada 15 s, ventana 120 s | 1 Pod cada 30 s, ventana 180 s | Evitar el salto 5 → 0. |
| Orquestador | 2 réplicas fijas | KEDA 2–3 | Su cola llegó a **14 851 mensajes** en la rampa; era el cuello de botella de las SAGA. |
| HPA sol/s por Pod y subida | 10; +100 % o +4 Pods cada 15 s | Ajuste 1: 8 y +2 Pods cada 15 s · **Final: 10 y +1 Pod cada 30 s** | El ajuste 1 reaccionó en 28 s frente a 67 s, pero arrancó 3 Pods de golpe en un nodo saturado y los errores del salto subieron de 8,1 % a 28,6 %. El arranque de Python más Envoy roba CPU al servicio. |
| Ventana del Prometheus Adapter | `[2m]` | `[1m]` | Con `[2m]` la tasa seguía al pico a la mitad de velocidad. |
| HPA *scaleDown* | 100 % cada 15 s | 1 Pod por minuto | De 5 a 2 de golpe al vencer la ventana; si vuelve el pico, no quedaban réplicas calientes. |

Resultados antes y después: `docs/resultados-tarea7.md`. El ajuste de KEDA eliminó la oscilación (5–9 activaciones por corrida → 1). La mejora de los SLO **no se pudo demostrar**: los errores empeoraron en cada corrida y el entorno se degradó con las horas (swap, WAL retenido, tablas 4 veces más grandes). La corrida de control quedó pendiente; ver el análisis 7 de los resultados.

## Consecuencias

**Positivas**

- Los consumidores escalan con la señal adelantada (la cola) y vuelven a 0 sin intervención: en la prueba de escalado a cero, KEDA activó facturación ~8 s después del primer pedido y los pedidos quedaron confirmados a los 26,6 s.
- Las credenciales de RabbitMQ que usa KEDA no aparecen en ningún manifiesto, y el usuario no puede consumir ni publicar.
- El máximo de réplicas está acotado por un presupuesto explícito de conexiones a PostgreSQL. El pico de conexiones medido fue de 84, por debajo de las 97 disponibles.

**Negativas y riesgos aceptados**

- **En un solo nodo, escalar no da capacidad nueva.** El nodo llega al 92–96 % de CPU (7,4–7,7 de 8 núcleos) con ~22–25 sol/s del flujo completo. La aplicación usa ~1,1 núcleos; el resto se lo llevan los sidecars, el borde, PostgreSQL, RabbitMQ, el kernel (red) y el propio generador de carga. Por encima de ese punto, más réplicas no bajan la p95.
- **El plano de control compite con la carga.** En el pico, el `kube-controller-manager`, que ejecuta el controlador del HPA, perdió su liderazgo por tiempos de espera del API server y se reinició. Mientras tanto, el HPA no decide. En producción el plano de control va en nodos propios (ADR-0003).
- Facturación en cero: `GET /facturas/{id}` responde 503 hasta que arranca. Alternativas: desnormalizar el número de factura en `pedidos`, o el complemento HTTP de KEDA.
- Contar los mensajes en proceso hace que una réplica a plena capacidad cuente como «llena». El escalado sube algo antes y baja algo después, a cambio de no oscilar.

**Siguiente paso (Proyecto Final / nube):** varios nodos con Cluster Autoscaler o Karpenter, para que el HPA y KEDA tengan dónde colocar las réplicas. Además, un pool de conexiones (PgBouncer) delante de PostgreSQL, para que el máximo de réplicas no lo fije `max_connections`.
