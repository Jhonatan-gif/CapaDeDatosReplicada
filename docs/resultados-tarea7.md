# Resultados de la Tarea 7 · Escalado automático basado en métricas y eventos

Todo se midió en el laboratorio de este equipo:

- **Equipo anfitrión:** Windows, 16 hilos lógicos y 15,5 GB de RAM.
- **Docker / WSL2:** 8 vCPU y 9 GB. Antes eran 12 GB; ver Hallazgo H1.
- **Clúster:** kind `logiandes` de **un nodo**, Kubernetes 1.37.
- **Malla:** Istio 1.32.2.
- **Plataforma de escalado:** metrics-server 0.9.0, Prometheus 3.17 (scrape cada 10 s), Prometheus Adapter 0.12.0, KEDA 2.21.2 y Grafana 12.3.
- **Dependencias en la misma máquina virtual:** PostgreSQL/Patroni (T3), RabbitMQ (T5), Keycloak y el borde (T6).
- **Generador de carga:** k6 2.4, que también corre en la misma máquina virtual.

Los otros 4 clústeres kind del equipo se detuvieron durante las pruebas. El almacenamiento de la Tarea 4 también se detuvo, para liberar memoria.

Las cifras salen de `load/resultados/` (una carpeta por corrida) y de `scaling/evidencias/`.

> **Carga de referencia.** El volumen de negocio de la Tarea 1 es de ≈ 2 500 pedidos/día; el pico es ≈ 3 veces eso (ADR-0004), menos de 1 pedido/s. Con esa carga el escalado nunca se dispararía. La «carga media» de estos experimentos es **15 sol/s**: la mayor que el nodo sostiene con holgura (carga moderada: p95 71 ms y 0 errores). La rampa llega a 3 veces esa carga (45 sol/s) y el pico a 4 veces (60 sol/s). El 85 % de las solicitudes son `POST /api/pedidos` y cada uno dispara una SAGA completa, con mensajes a rastreo, facturación y notificaciones.

## Requisitos frente a evidencias

| Requisito | Evidencia | Archivo |
|---|---|---|
| Preparación: metrics-server, Prometheus, Adapter, KEDA; `kubectl top pods` | Instalados con Helm (versiones fijadas). Las 3 APIs de métricas responden: `metrics.k8s.io`, `custom.metrics.k8s.io` y `external.metrics.k8s.io` | `scaling/plataforma/`, `scaling/scripts/instalar-plataforma.sh` |
| Paso 1 · requests, limits y sondas con datos | Carga moderada de 6 min con réplicas fijas; requests = p95 por Pod. Tres sondas distintas; la de vida no depende de nada externo; sin `replicas` en los Deployments autoescalados | `scaling/evidencias/paso1-dimensionamiento-20261228/`, `k8s/base/dimensionamiento.json` |
| Paso 2 · HPA v2 con `ContainerResource` y sol/s vía Prometheus Adapter | HPA `pedidos` 2–5 con CPU del contenedor `pedidos` al 60 % y `http_requests_per_second` por Pod | `scaling/hpa/pedidos.yaml`, `scaling/plataforma/prometheus-adapter.yaml` |
| Paso 3 · KEDA por cola con escalado a cero y credenciales en Secret | `ScaledObject` por consumidor; facturación y notificaciones en 0; rastreo con mínimo 1 (justificado); `TriggerAuthentication` → Secret | `scaling/keda/`, `scaling/evidencias/paso3-escalado-a-cero-20261228-004908/` |
| Paso 4 · Tres perfiles a través del borde con muestras cada ≤ 15 s | Rampa, pico y sostenida (20 min a 30 sol/s); muestras cada 10 s de réplicas, p95, errores, colas y CPU por Pod | `load/`, `load/resultados/` |
| Paso 5 · Análisis, ajuste y repetición | Dos iteraciones de ajuste, con el pico repetido en cada una; ADR 0008 | `scaling/evidencias/config-*`, `docs/adr/0008-estrategia-de-escalado.md` |

## Paso 1 · Requests, limits y sondas

Carga moderada: 15 sol/s durante 6 min, con pedidos en 2 réplicas y los demás en 1, sin autoescalado. Hubo 5 099 solicitudes, **0 errores y p95 de 71 ms**. Consumo por Pod en la ventana estable (`consumo-por-servicio.tsv`):

| Servicio | CPU app m (media / p95 / máx) | CPU proxy m | Memoria app MiB | **request CPU / mem** | **limit CPU / mem** | Proxy request |
|---|---|---|---|---|---|---|
| pedidos | 79 / 82 / 83 | 66 / 72 / 72 | 35 / 36 / 36 | **150m / 64Mi** | 1 / 256Mi | 75m / 64Mi |
| orquestador | 133 / 137 / 138 | 89 / 95 / 96 | 42 / 48 / 48 | **150m / 64Mi** | 1 / 256Mi | 100m / 64Mi |
| rastreo | 105 / 110 / 110 | 75 / 79 / 80 | 34 / 34 / 34 | **125m / 64Mi** | 1 / 256Mi | 80m / 64Mi |
| facturación | 56 / 59 / 59 | 44 / 47 / 48 | 34 / 34 / 34 | **75m / 64Mi** | 1 / 256Mi | 50m / 64Mi |
| notificaciones | 42 / 44 / 44 | 36 / 40 / 40 | 34 / 34 / 34 | **50m / 64Mi** | 1 / 256Mi | 50m / 64Mi |

- **Request de CPU:** el p95 por Pod, redondeado hacia arriba. A pedidos se le dio margen (150m frente a 82m) para que el HPA al 60 % (90m) no escale con la carga media.
- **Memoria:** el request de 64 Mi es ≈ 1,3 veces el máximo observado. El límite de 256 Mi deja margen para picos de Python.
- **Límite de CPU:** 1 núcleo, el techo práctico de un proceso Python por el GIL.
- **Proxy:** el sidecar de Istio pide 50–100m. Se le fijó `concurrency: 2`; Envoy abría 8 hilos por Pod.

| Sonda | Ruta | Comprobación | Parámetros | Por qué |
|---|---|---|---|---|
| `startupProbe` | `/salud` | El proceso HTTP responde | cada 2 s, hasta 30 fallos (60 s) | Protege el arranque (sidecar y conexión a RabbitMQ) sin alargar la sonda de vida |
| `readinessProbe` | `/listo` | PostgreSQL responde (`SELECT 1`, 2 s) y, si consume, hay consumidores conectados a RabbitMQ. **Un pool ocupado cuenta como listo** (H3) | cada 5 s, timeout 3 s, 2 fallos | Saca el Pod del balanceo si pierde sus dependencias |
| `livenessProbe` | `/salud` | Solo el proceso; **no toca PostgreSQL ni RabbitMQ** | cada 10 s, timeout 5 s, 6 fallos | Si cae la base de datos, reiniciar Pods no la arregla y provocaría reinicios en cascada |

## Paso 2 · HPA de pedidos

- **Regla del Prometheus Adapter:**
  - `sum(rate(http_server_request_duration_seconds_count{…}[1m])) by (pod)`, publicada como `http_requests_per_second`. Con `[2m]` antes del ajuste.
  - Comprobada con `kubectl get --raw /apis/custom.metrics.k8s.io/v1beta1/namespaces/logiandes/pods/*/http_requests_per_second`.
  - En el HPA se ve como `cpu: 56%/60%, 7500m/10`.
- **HPA:**
  - `ContainerResource` CPU del contenedor `pedidos` al 60 %;
  - `Pods` `http_requests_per_second` con valor medio de 10;
  - mín. 2, máx. 5;
  - máximo justificado por el presupuesto de conexiones a PostgreSQL, ADR-0008. El pico medido fue de 84 conexiones, frente a ≈ 97 disponibles.

## Paso 3 · KEDA y escalado a cero

| ScaledObject | Cola | mín. | máx. | Objetivo |
|---|---|---|---|---|
| facturación | `facturacion.entrada` | **0** | 4 | 20 mensajes por réplica |
| notificaciones | `notificaciones.entrada` | **0** | 4 | 20 |
| rastreo | `rastreo.entrada` | **1** | 3 | 20 |
| orquestador (desde el ajuste) | `orquestador.entrada` | 2 | 3 | 20 |

**Rastreo no escala a cero.** Sirve la consulta síncrona del portal y es el primer paso de la SAGA. Ver ADR-0008.

**Credenciales:**
- La `TriggerAuthentication` `keda-rabbitmq` toma `host`, `tls` y `ca` del Secret `keda-rabbitmq`, creado por `scaling/scripts/crear-secreto-keda.sh`.
- El usuario `svc-keda` tiene permisos `^$`:
  - lee `GET /api/queues/logiandes/facturacion.entrada`;
  - consumir devuelve 401;
  - publicar en `logiandes.eventos` devuelve `403 ACCESS_REFUSED`.

**Escalado desde cero** (`scaling/pruebas/escalado-desde-cero.sh`), con facturación y notificaciones en 0:

| t (s) | Evento |
|---|---|
| 0,7–1,8 | 5 × `POST /api/pedidos` → 201 (PENDIENTE) |
| 2,2 | `GET /api/pedidos/{id}/factura` → **503** (facturación en 0 réplicas) |
| ≈ 8–9 | KEDA: `Scaled up replica set notificaciones/facturacion from 0 to 1` |
| ≈ 26–28 | Pods listos (sidecar, sonda de arranque y conexión a RabbitMQ y PostgreSQL) |
| 26,6–28,0 | Los 5 pedidos pasan a **CONFIRMADO** |
| 26,9 | `GET …/factura` → **200** |

Después, los dos servicios **volvieron a 0** sin intervención. **Arranque en frío ≈ 26 s**, muy por debajo del tiempo límite de la SAGA (300 s).

## Paso 4 · Pruebas de carga y Tabla 1

Corridas válidas, todas con la flota liberada antes de empezar (H4). Gráficas en `docs/informe/figuras/t7-*.png`. Datos con paso de 10 s en `load/resultados/<corrida>/prometheus.json` y `muestras.tsv`.

| Perfil | Réplicas mín./máx. observadas (listas) | Tiempo de reacción | p95 (ms) | Tasa de error | ¿Oscilación? | Ajuste aplicado |
|---|---|---|---|---|---|---|
| **Rampa** 5→45 sol/s | pedidos 2/5 · rastreo 1/3 · facturación 0/5 · notificaciones 0/4 · orquestador 2/2 | HPA 14 s (2→3, min 4) · KEDA desde 0: facturación 20 s, notificaciones 10 s | 10 193 | 8,80 % | **Sí:** facturación 7 activaciones y 7 desactivaciones (0↔N), notificaciones 5 y 5 | — (configuración inicial) |
| **Pico** 15→60→15 | pedidos 3/5 · facturación 0/5 · notificaciones 0/4 · orquestador 2/2 | HPA al salto: 67 s (3→4) | 10 068 | 9,17 % (salto: 8,1 %) | **Sí:** facturación 5 y 5, notificaciones 5 y 6 | — |
| **Sostenida** 30 sol/s, 20 min | pedidos 2/4 · facturación 0/5 · notificaciones 0/4 · orquestador 2/2 | HPA 41 s (2→3, min 1,7) | 1 609 | 0,43 % | **Sí:** facturación 9 y 8, notificaciones 5 y 5 | — |
| **Pico (tras ajuste 1)** | pedidos 2/5 · facturación 0/4 · notificaciones 0/4 · orquestador **2/3** | HPA al salto: **28 s** (2→3) | 11 521 | 16,43 % (salto: **28,6 %**) | **No:** facturación 1 y 1, notificaciones 1 y 1 | KEDA cuenta los mensajes en proceso, `cooldown` 300 s, orquestador con KEDA, HPA a 8 sol/s y +2 Pods cada 15 s, Adapter con `[1m]` |
| **Pico (tras ajuste 2, final)** | pedidos 1/5 (un Pod no listo un momento) · facturación 0/4 · notificaciones 0/4 · orquestador 2/3 | HPA al salto: 48 s (2→3) | 14 694 | 32,50 % (salto: 67,1 %) | **No:** facturación 1 y 0, notificaciones 1 y 1 | Ajuste 1 con el HPA a 10 sol/s y +1 Pod cada 30 s |

Consistencia de la SAGA al final de cada corrida (`estado-final-bd.txt`): **0 SAGA en estado no final y 0 facturas duplicadas**. Las cancelaciones `SIN_VEHICULO` (~16 %) son la zona Galápagos, que no tiene vehículos a propósito: es el caso de compensación de la Tarea 5.

| Corrida | Confirmadas | Canceladas (sin vehículo · factura rechazada · tiempo agotado) |
|---|---|---|
| Rampa | 22 314 | 4 487 · 441 · 23 |
| Pico | 15 690 | 3 174 · 330 · 0 |
| Sostenida | 27 627 | 5 590 · 532 · 4 |
| Pico tras ajuste 1 | 14 703 | 3 121 · 298 · 0 |
| Pico tras ajuste 2 | 13 245 | 2 700 · 251 · 6 |

## Paso 5 · Análisis

1. **Capacidad del nodo (el límite dominante).**
   - El nodo pasa del 92 % de CPU (7,4 de 8 núcleos) desde ~22 sol/s del flujo completo: minuto 4 de la rampa.
   - La aplicación usa solo ≈ 1,1 núcleos y los sidecars ≈ 0,7. El resto se lo llevan el borde, PostgreSQL, RabbitMQ (3 nodos), Keycloak, Prometheus, el kernel (red, `softirq` 0,8 núcleos y `system` 2,1) y el propio k6.
   - Por encima de ese punto, el HPA y KEDA **piden** más réplicas y Kubernetes las **coloca**: la CPU *solicitada* llegó como máximo a 4,0 de 8 núcleos y no hubo ningún evento `FailedScheduling`; los Pods en `Pending` observados (hasta 5) eran arranques. Pero no hay CPU *real* para ellas.
   - Es el límite que el docente pide documentar. Más réplicas en un nodo saturado no bajan la p95.
2. **Tiempo de reacción.**
   - HPA: entre 14 y 67 s desde que la carga supera la capacidad de las réplicas listas hasta tener una más. Se suman la ventana de la tasa (`[2m]`), el scrape (10 s), el ciclo del HPA (15 s) y el arranque del Pod (≈ 20 s con sidecar).
   - Con el ajuste 1 bajó a 28 s en el pico.
   - KEDA activa desde 0 en 10–20 s en carga (sondeo de 10 s y arranque).
3. **Oscilación.**
   - Con `excludeUnacknowledged: true`, facturación y notificaciones se apagaban y encendían **5–9 veces por corrida**. Los consumidores se llevan la cola a memoria (prefetch 10 × 2) y KEDA veía «0 listos» aunque hubiera trabajo en curso.
   - Contando listos + en proceso, el ajuste lo redujo a **1 activación** por corrida.
   - El HPA de pedidos no osciló en ninguna corrida: 1–2 cambios de sentido, por la ventana de bajada de 300 s.
4. **Arranque en frío.**
   - ≈ 26 s en reposo, ≈ 10–20 s bajo carga hasta la primera réplica lista.
   - No rompe la SAGA (límite de 300 s), pero sí la consulta síncrona de facturas (503) mientras está en cero.
   - Rastreo no escala a cero por esa razón.
5. **SLO.**
   - Solo la carga moderada (15 sol/s) cumple los dos SLO.
   - La sostenida a 30 sol/s cumple el de errores casi del todo (0,43 %) pero no el de p95 (1,6 s). Su cola del orquestador crece sin parar hasta ≈ 10⁴: con 2 réplicas fijas no da abasto.
   - La rampa y el pico superan el punto de saturación: 504 del borde, que espera hasta 10 s.
6. **Ajuste 1: el efecto que no se esperaba.**
   - Eliminó la oscilación y aceleró la reacción del HPA.
   - Pero **empeoró los errores durante el salto, de 8,1 % a 28,6 %**: el HPA más agresivo arrancó 3 Pods de golpe, más el orquestador y los consumidores, que ya no se apagaban.
   - Cada arranque (Python más el proxy Envoy) consume CPU del mismo nodo que está sirviendo el pico.
   - **En un nodo saturado, escalar más rápido es contraproducente.** De ahí el ajuste 2: se conservan los cambios de KEDA y la subida del HPA pasa a ser gradual.
7. **Ajuste 2 y deriva del entorno (conclusión con reservas).**
   - El ajuste 2 tampoco mejoró los errores: 67,1 % durante el salto y 32,5 % en total. Los errores empeoraron en cada corrida (9,2 % → 16,4 % → 32,5 %), con independencia del sentido del cambio de configuración.
   - En la ventana base (min 0–8, 15 sol/s) las tres corridas dieron **0 % de errores**: la diferencia aparece solo bajo saturación.
   - A la vez, el entorno se fue degradando con las horas: 1 GB de swap en la máquina virtual, 1,4 GB de WAL retenido (el archivado al almacenamiento de la T4, detenido para liberar memoria, fallaba) y tablas de outbox y de mensajes procesados 4 veces más grandes (hasta 775 000 filas).
   - Por eso **la comparación de SLO entre configuraciones no es concluyente**. Se empezó una corrida de control (configuración inicial en el mismo estado del entorno), pero se interrumpió en el minuto 9 por el plazo de entrega; queda pendiente.
   - Lo que **sí** queda demostrado con independencia de la deriva: el ajuste de KEDA elimina la oscilación (5–9 activaciones → 1) y el orquestador escala a 3.
   - La configuración final conserva los cambios de KEDA (verificados) y un HPA gradual. Los SLO por encima de ~22 sol/s exigen más capacidad (varios nodos) y no más ajuste.

## Hallazgos y correcciones

| ID | Hallazgo | Corrección |
|---|---|---|
| H1 | La primera rampa coincidió con el agotamiento de memoria del equipo anfitrión: `.wslconfig` daba 12 GB a WSL en un equipo de 15,5 GB, con 74 MB disponibles y ~19 000 páginas/s. El plano de control entró en bucle de reinicios y el 99,5 % de las solicitudes agotó el tiempo | WSL limitado a 9 GB con `autoMemoryReclaim=dropCache` (con autorización del dueño del equipo); almacenamiento de la T4 detenido durante las pruebas; corrida archivada en `load/resultados/invalidas/` |
| H2 | Cada sidecar Envoy arrancaba 8 hilos de trabajo, uno por núcleo visible | `proxy.istio.io/config: { concurrency: 2 }` |
| H3 | La sonda de disponibilidad pedía una conexión al pool: con el pool ocupado por la carga respondía 503 y **sacaba Pods del balanceo justo en el pico**. En la rampa, 2 de 5 Pods de pedidos quedaron «no listos» y concentraron la carga en los otros | `PoolTimeout` → listo («pool ocupado»); solo un error real de la base de datos marca no listo. Imagen 1.3 |
| H4 | La flota de vehículos de la simulación (32 000 cupos) nunca se libera. Se agotó a mitad de la segunda rampa y desde entonces todas las SAGA se cancelaban, así que facturación no recibía trabajo | `load/nueva-jornada.sh` libera la flota antes de cada corrida (cupo de 8 000 por vehículo). Las corridas afectadas quedan archivadas |
| H5 | Bajo saturación, el `kube-controller-manager`, que ejecuta el controlador del HPA, **perdió su liderazgo** por tiempos de espera del API server y se reinició. Mientras tanto, el HPA no decide | Documentado (ADR-0008). En producción el plano de control va en nodos propios |
| H6 | KEDA con `excludeUnacknowledged: true` oscilaba 0↔N (5–9 veces por corrida) | Contar listos + en proceso y `cooldown` de 300 s → 1 activación |
| H7 | El orquestador, con 2 réplicas fijas, fue el cuello de botella: su cola llegó a 14 851 mensajes en la rampa | KEDA 2–3 para el orquestador |
| H8 | El histograma del servidor tiene su último límite en 5 s, así que la p95 del servidor satura en 5 000 ms | La p95 de la Tabla 1 es la del cliente k6; se documenta el tope en las gráficas |

## Actualización de la revisión Well-Architected · pilar de eficiencia del rendimiento

| ID | Riesgo o pregunta | Estado tras la T7 | Comentario |
|---|---|---|---|
| PERF-1 Selección de recursos | Sin requests ni limits | **Mitigado** | Requests a partir del p95 medido, límites de memoria y de CPU de 1 núcleo, proxy dimensionado |
| PERF-2 Elasticidad | Réplicas fijas | **Mitigado** | HPA en la API; KEDA por cola en consumidores y orquestador, con escalado a cero donde se tolera |
| PERF-3 Métrica correcta | CPU como única señal | **Mitigado** | sol/s por Pod en la API; longitud de cola, que es una señal adelantada, en los consumidores |
| PERF-4 Revisión con datos | Sin pruebas de carga | **Mitigado** | 4 perfiles con k6 conservados en `load/` para el Proyecto Final |
| PERF-5 Capacidad de la plataforma | — | **Nuevo · Abierto → PF** | Un solo nodo: el escalado no añade CPU. Hace falta un clúster de varios nodos con Cluster Autoscaler o Karpenter |
| PERF-6 Conexiones a la BD | — | **Nuevo · Abierto → PF** | `max_connections = 100` limita el máximo de réplicas (pico de 84). Hace falta PgBouncer en modo transacción |
| PERF-7 Plano de control | — | **Nuevo · Abierto → PF** | Comparte CPU con la carga (H5) |
| R-31 | Sin trazas distribuidas | Abierto → PF | Las métricas de la T7 ya permiten ubicar el cuello de botella por cola y por servicio |
