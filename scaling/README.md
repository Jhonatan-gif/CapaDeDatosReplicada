# scaling/ · Escalado automático (Tarea 7)

Escalado de los servicios de LogiAndes en el clúster kind `logiandes` de la Tarea 6 (malla Istio,
borde con WAF y JWT). Decisiones en [`docs/adr/0008-estrategia-de-escalado.md`](../docs/adr/0008-estrategia-de-escalado.md);
resultados en [`docs/resultados-tarea7.md`](../docs/resultados-tarea7.md).

| Carpeta / archivo | Qué contiene |
|---|---|
| `plataforma/` | Valores de Helm (versiones fijadas): metrics-server 0.9.0, Prometheus 3.17 + kube-state-metrics + node-exporter, Prometheus Adapter 0.12.0 (regla `http_requests_per_second`), Grafana 12.3, KEDA 2.21.2 |
| `hpa/pedidos.yaml` | HPA `autoscaling/v2` de la API de pedidos: CPU del contenedor de la aplicación (`ContainerResource`, excluye el proxy) + solicitudes/s por Pod (Prometheus Adapter). 2–5 réplicas |
| `keda/` | `TriggerAuthentication` (credenciales desde un Secret) y un `ScaledObject` por consumidor: facturación y notificaciones 0–4, rastreo 1–3, orquestador 2–3 (este último añadido en el ajuste) |
| `dashboards/logiandes-escalado.json` | Tablero de Grafana: réplicas, HPA, sol/s, p95, errores, colas, CPU por Pod, Pods Pending, métrica de KEDA |
| `scripts/instalar-plataforma.sh` | Instala la plataforma (idempotente) |
| `scripts/crear-secreto-keda.sh` | Crea el Secret `keda-rabbitmq` desde `messaging/.secretos/svc-keda` (fuera de Git) |
| `pruebas/escalado-desde-cero.sh` | Demuestra el escalado a cero y mide el arranque en frío |
| `evidencias/` | Dimensionamiento (Paso 1), escalado a cero (Paso 3) y configuración anterior al ajuste |

## Puesta en marcha

```bash
HELM=/ruta/helm bash scaling/scripts/instalar-plataforma.sh
bash scaling/scripts/crear-secreto-keda.sh
kubectl --context kind-logiandes apply -f scaling/keda/ -f scaling/hpa/
kubectl --context kind-logiandes top pods -n logiandes          # metrics-server
kubectl --context kind-logiandes get --raw "/apis/custom.metrics.k8s.io/v1beta1/namespaces/logiandes/pods/*/http_requests_per_second"
kubectl --context kind-logiandes -n logiandes get hpa,scaledobject
```

Grafana: `kubectl --context kind-logiandes -n monitoreo port-forward svc/grafana 3000:80`
(usuario `admin`, contraseña en `scaling/.secretos/grafana_admin`).

## Credenciales

- KEDA usa el usuario de RabbitMQ `svc-keda`: etiqueta `monitoring` y permisos `^$` en el vhost (lee
  la API de gestión, no puede consumir ni publicar; comprobado con 401/403). La URL con la
  contraseña solo existe en el Secret `keda-rabbitmq`; la `TriggerAuthentication` lo referencia.
- La contraseña de Grafana está en `scaling/.secretos/` (ignorado por Git).
