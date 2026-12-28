"""Exporta de Prometheus las series de una prueba (paso de 10 s) a un JSON.
uso: python exportar_prometheus.py <url> <inicio_epoch> <fin_epoch> <perfil> <salida.json>"""
import json
import sys
import urllib.parse
import urllib.request

URL, INI, FIN, PERFIL, SAL = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5]
N = 'namespace="logiandes"'
P = f'perfil="{PERFIL}"'
CONSULTAS = {
    "replicas_listas": f'kube_deployment_status_replicas_ready{{{N}}}',
    "replicas_deseadas_hpa": f'kube_horizontalpodautoscaler_status_desired_replicas{{{N}}}',
    "rps_pedidos_por_pod": f'sum by (pod) (rate(http_server_request_duration_seconds_count{{{N},pod=~"pedidos-.*"}}[1m]))',
    "rps_pedidos_total": f'sum(rate(http_server_request_duration_seconds_count{{{N},pod=~"pedidos-.*"}}[1m]))',
    "p95_servidor_post_s": f'histogram_quantile(0.95, sum by (le) (rate(http_server_request_duration_seconds_bucket{{{N},pod=~"pedidos-.*",method="POST"}}[1m])))',
    "k6_p95_s": f'max by (name) (k6_http_req_duration_p95{{{P},api="si"}})',
    "k6_solicitudes_por_s": f'sum(rate(k6_http_reqs_total{{{P},api="si"}}[30s]))',
    "k6_errores_por_s": f'sum(rate(k6_http_reqs_total{{{P},api="si",expected_response="false"}}[30s]))',
    "k6_por_codigo_por_s": f'sum by (status) (rate(k6_http_reqs_total{{{P},api="si"}}[30s]))',
    "colas_listos": 'max by (queue) (rabbitmq_detailed_queue_messages_ready{queue=~"(facturacion|rastreo|notificaciones|orquestador|pedidos)\\\\.entrada"})',
    "colas_sin_confirmar": 'max by (queue) (rabbitmq_detailed_queue_messages_unacked{queue=~"(facturacion|rastreo|notificaciones|orquestador|pedidos)\\\\.entrada"})',
    "keda_valor_metrica": 'max by (scaledObject) (keda_scaler_metrics_value)',
    "cpu_app_por_pod": f'sum by (pod) (rate(container_cpu_usage_seconds_total{{{N},container!="",container!="POD",container!="istio-proxy"}}[1m]))',
    "cpu_proxy_por_pod": f'sum by (pod) (rate(container_cpu_usage_seconds_total{{{N},container="istio-proxy"}}[1m]))',
    "mem_app_por_pod": f'sum by (pod) (container_memory_working_set_bytes{{{N},container!="",container!="POD",container!="istio-proxy"}})',
    "cpu_borde": 'sum by (container) (rate(container_cpu_usage_seconds_total{namespace="borde",container!="",container!="POD"}[1m]))',
    "mensajes_por_s_servicio": f'sum by (app) (label_replace(rate(logiandes_mensajes_procesados_total{{{N}}}[1m]), "app", "$1", "pod", "([a-z]+)-.*"))',
    "pods_pending": f'sum(kube_pod_status_phase{{{N},phase="Pending"}})',
    "cpu_nodo_fraccion": '1 - avg(rate(node_cpu_seconds_total{mode="idle"}[1m]))',
    "cpu_solicitada_nodo": 'sum(kube_pod_container_resource_requests{resource="cpu"})',
}
out = {"perfil": PERFIL, "inicio": INI, "fin": FIN, "paso_s": 10, "consultas": CONSULTAS, "series": {}}
for nombre, q in CONSULTAS.items():
    qs = urllib.parse.urlencode({"query": q, "start": INI, "end": FIN, "step": 10})
    with urllib.request.urlopen(f"{URL}/api/v1/query_range?{qs}", timeout=60) as r:
        res = json.loads(r.read())["data"]["result"]
    out["series"][nombre] = [{"etiquetas": {k: v for k, v in s["metric"].items() if k in ("pod", "deployment", "horizontalpodautoscaler", "queue", "scaledObject", "name", "status", "app", "container")},
                              "valores": [[int(t), (None if v in ("NaN", "+Inf", "-Inf") else float(v))] for t, v in s["values"]]} for s in res]
    print(f"{nombre}: {len(res)} series")
json.dump(out, open(SAL, "w"), indent=0)
