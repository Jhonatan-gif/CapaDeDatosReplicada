# Observabilidad (Proyecto Final · Componente 3)

| Archivo | Qué es |
|---|---|
| `reglas-slo.yaml` | Reglas de registro del SLI del SLO-1 (API de pedidos: no-5xx y < 400 ms, 99,9 % en 30 días), presupuesto de error restante y **alertas por tasa de consumo con ventanas múltiples** (14,4× en 1 h/5 min, 6× en 6 h/30 min, 1× en 3 d/6 h) más la alerta de DLQ. Se aplican como valores de Helm del chart `prometheus`. |
| `tablero-operativo.json` | Tablero de Grafana como código: SLI de disponibilidad, p95, tasa de error, presupuesto restante, colas y DLQ, réplicas por servicio, CPU del nodo y tráfico del borde (403/429). |
| `../docs/runbooks/slo-api-pedidos.md` | Runbook de las alertas de presupuesto de error. |

Aplicar: `make observabilidad` (equivale a `helm upgrade prometheus ... -f scaling/plataforma/prometheus.yaml -f observability/reglas-slo.yaml` y crear el ConfigMap del tablero).

## Pendiente (reconocido en el informe)
- **Loki y trazas con `trace_id`**: no se desplegaron por capacidad del laboratorio (un nodo con 8 núcleos ya saturado a ~22 sol/s). La correlación actual se hace con `x-request-id` del borde y de Envoy y con el `message_id`/`pedido_id` de los mensajes. Plan: Loki + OpenTelemetry Collector con propagación `traceparent` en las cabeceras AMQP.
- **Contadores 403/429 del borde**: Nginx no exporta métricas por código; el panel usa las respuestas observadas por el sidecar del borde y el registro de ModSecurity. Plan: `nginx-prometheus-exporter` o métricas desde Loki.
