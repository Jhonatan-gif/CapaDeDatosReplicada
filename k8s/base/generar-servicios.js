// Genera k8s/base/servicios.yaml desde k8s/base/dimensionamiento.json (Tarea 7).
//   node k8s/base/generar-servicios.js
// - Los Deployments que se autoescalan (HPA o KEDA) NO llevan `replicas`: el número lo decide
//   el autoescalador; si el manifiesto lo fijara, cada `kubectl apply` lo pisaría.
// - Tres sondas distintas: startup (/salud, hasta 60 s para arrancar), readiness (/listo:
//   PostgreSQL y, si consume, RabbitMQ) y liveness (/salud: solo que el proceso responde, sin
//   depender de servicios externos, para no reiniciar Pods sanos cuando cae una dependencia).
// - Anotaciones prometheus.io/*: Istio fusiona las métricas de la aplicación (:9464) con las del
//   sidecar y las publica en :15020, que Prometheus lee sin atravesar el mTLS estricto.
const fs = require("fs");
const path = require("path");
const cfg = JSON.parse(fs.readFileSync(path.join(__dirname, "dimensionamiento.json"), "utf8"));
const out = [`# GENERADO por k8s/base/generar-servicios.js desde dimensionamiento.json: no editar a mano.
# Servicios de LogiAndes (Tarea 5) en Kubernetes (Tarea 6), con recursos, sondas y métricas (Tarea 7).
# - Una ServiceAccount por servicio: es la identidad SPIFFE que usa la malla
#   (spiffe://cluster.local/ns/logiandes/sa/svc-<servicio>) en las AuthorizationPolicy.
# - automountServiceAccountToken: false (no usan la API de Kubernetes).
# - Secretos: Secret svc-<servicio>, creado por k8s/scripts/crear-secretos-k8s.sh.
# - RabbitMQ y HAProxy quedan fuera del clúster: hostAliases con sus IP fijas.
# - Sin «replicas» en los Deployments autoescalados: pedidos (HPA, scaling/hpa/) y rastreo,
#   facturacion y notificaciones (KEDA, scaling/keda/). El orquestador tiene 2 réplicas fijas.`];
for (const [s, c] of Object.entries(cfg.servicios)) {
  const env = { SERVICIO: s, RABBIT_PASSWORD_FILE: "/run/secrets/logiandes/rabbit", PG_PASSWORD_FILE: "/run/secrets/logiandes/bd",
    RABBIT_CA: "/certs/rabbit-ca.crt", PG_CA: "/certs/pg-ca.crt", CATALOGO: "/catalogo", ...c.env };
  const escala = c.autoescala ? `  # réplicas: las decide ${c.autoescala === "hpa" ? "el HPA (scaling/hpa/pedidos.yaml)" : `KEDA (scaling/keda/${s}.yaml)`}` : `  replicas: ${c.replicas}`;
  out.push(`---
apiVersion: v1
kind: ServiceAccount
metadata: { name: svc-${s}, namespace: logiandes, labels: { app: ${s} } }
automountServiceAccountToken: false
---
apiVersion: apps/v1
kind: Deployment
metadata: { name: ${s}, namespace: logiandes, labels: { app: ${s} } }
spec:
${escala}
  selector: { matchLabels: { app: ${s} } }
  template:
    metadata:
      labels: { app: ${s}, version: "${cfg.imagen.split(":")[1]}" }
      annotations:
        sidecar.istio.io/proxyCPU: "${c.proxyCpu}"
        sidecar.istio.io/proxyMemory: "${c.proxyMem}"
        sidecar.istio.io/proxyMemoryLimit: "128Mi"
        # Envoy arranca por defecto tantos hilos de trabajo como núcleos ve el nodo (8); con 2 basta
        # para el tráfico de un Pod y se reduce la contención de CPU del nodo único (Tarea 7, ADR 0008).
        proxy.istio.io/config: '{ "concurrency": 2 }'
        prometheus.io/scrape: "true"
        prometheus.io/port: "9464"
        prometheus.io/path: /metrics
    spec:
      serviceAccountName: svc-${s}
      automountServiceAccountToken: false
      terminationGracePeriodSeconds: 30
      hostAliases:
        - { ip: "10.0.13.11", hostnames: [rabbit1] }
        - { ip: "10.0.13.12", hostnames: [rabbit2] }
        - { ip: "10.0.13.13", hostnames: [rabbit3] }
        - { ip: "10.0.11.10", hostnames: [haproxy] }
      securityContext: { runAsNonRoot: true, runAsUser: 10001, runAsGroup: 10001, fsGroup: 10001, seccompProfile: { type: RuntimeDefault } }
      containers:
        - name: ${s}
          image: ${cfg.imagen}
          imagePullPolicy: IfNotPresent
          command: ["python", "-m", "${s}.app"]
          env:
${Object.entries(env).map(([k, v]) => `            - { name: ${k}, value: "${v}" }`).join("\n")}
          ports: [{ name: http, containerPort: 8080 }, { name: metricas, containerPort: 9464 }]
          startupProbe:   { httpGet: { path: /salud, port: 8080 }, periodSeconds: 2, timeoutSeconds: 2, failureThreshold: 30 }
          readinessProbe: { httpGet: { path: /listo, port: 8080 }, periodSeconds: 5, timeoutSeconds: 3, failureThreshold: 2 }
          livenessProbe:  { httpGet: { path: /salud, port: 8080 }, periodSeconds: 10, timeoutSeconds: 5, failureThreshold: 6 }
          resources:
            requests: { cpu: ${c.cpu}, memory: ${c.mem} }
            limits: { cpu: "${c.cpuLim}", memory: ${c.memLim} }
          securityContext: { allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: { drop: [ALL] } }
          volumeMounts:
            - { name: secretos, mountPath: /run/secrets/logiandes, readOnly: true }
            - { name: cas, mountPath: /certs, readOnly: true }
            - { name: catalogo, mountPath: /catalogo, readOnly: true }
      volumes:
        - { name: secretos, secret: { secretName: svc-${s}, defaultMode: 0440 } }
        - { name: cas, configMap: { name: cas-externas } }
        - { name: catalogo, configMap: { name: catalogo-esquemas } }`);
  if (c.service) out.push(`---
apiVersion: v1
kind: Service
metadata: { name: ${s}, namespace: logiandes, labels: { app: ${s} } }
spec:
  selector: { app: ${s} }
  ports: [{ name: http, port: 8080, targetPort: 8080, appProtocol: http }]`);
}
fs.writeFileSync(path.join(__dirname, "servicios.yaml"), out.join("\n") + "\n");
console.log("servicios.yaml generado:", Object.keys(cfg.servicios).join(", "));
