# Interfaz de operación de LogiAndes (Proyecto Final). Ejecutar desde la raíz con Git Bash o Linux.
# Laboratorio: Docker + kind. Producción (ADR-0003, enmienda T6): OpenTofu en infra/ + k3s en las VM.
SHELL := bash
K     := kubectl --context kind-logiandes
DEV   := infra/envs/dev
export MSYS_NO_PATHCONV=1

.PHONY: up secretos datos almacenamiento mensajeria k8s escalado observabilidad test chaos load down \
        infra-validar infra-plan infra-apply infra-destroy secretos-escanear tiempo-up

## ---- Despliegue completo (orden de dependencias) ----
up: secretos datos almacenamiento mensajeria k8s escalado observabilidad   ## todo desde cero
	@echo "LogiAndes desplegado"

secretos:          ## genera secretos y certificados locales (fuera de Git)
	bash data/scripts/generar-secretos.sh
	bash storage/scripts/generar-secretos.sh && bash storage/scripts/generar-certs.sh
	bash messaging/scripts/generar-secretos.sh && bash messaging/scripts/generar-certs.sh
	bash k8s/scripts/generar-secretos.sh && bash k8s/tls/generar-certs.sh

datos:             ## T3: etcd + Patroni (3 nodos) + HAProxy + pgBackRest
	bash data/scripts/levantar.sh && bash data/scripts/inicializar.sh

almacenamiento:    ## T4: Vault (desellado) + KES + MinIO 4 nodos + buckets y políticas + pgBackRest repo2
	bash storage/scripts/levantar.sh && bash storage/scripts/configurar-minio.sh && bash storage/scripts/conectar-pgbackrest.sh

mensajeria:        ## T5: RabbitMQ 3 nodos con colas de quórum, TLS y definiciones como código
	cd messaging && docker compose up -d
	bash messaging/scripts/configurar.sh

k8s:               ## T6: kind + Istio (mTLS STRICT) + Keycloak + borde WAF + servicios
	bash k8s/scripts/levantar.sh

escalado:          ## T7: metrics-server, Prometheus, Adapter, Grafana, KEDA, HPA y ScaledObjects
	bash scaling/scripts/instalar-plataforma.sh && bash scaling/scripts/crear-secreto-keda.sh
	$(K) apply -f scaling/keda/ -f scaling/hpa/

observabilidad:    ## PF: reglas SLO + alertas por tasa de consumo + tablero operativo
	helm upgrade prometheus prometheus-community/prometheus --version 31.3.3 -n monitoreo --reuse-values -f observability/reglas-slo.yaml
	$(K) -n monitoreo create configmap grafana-tablero-operacion --from-file=observability/tablero-operativo.json --dry-run=client -o yaml | $(K) apply -f -

tiempo-up:         ## mide el tiempo de despliegue desde cero (dato del RTO por pérdida del sitio)
	@inicio=$$(date +%s); $(MAKE) up; echo "tiempo de despliegue: $$(( $$(date +%s) - inicio )) s" | tee docs/tiempo-despliegue.txt

## ---- Pruebas ----
test:              ## prueba de humo: pedido extremo a extremo con token válido
	bash chaos/prueba-humo.sh

chaos:             ## experimentos de resiliencia del Componente 4 (bajo carga moderada)
	bash chaos/experimentos.sh

load:              ## perfil k6 de rampa: escalado de salida y de entrada
	bash load/ejecutar.sh rampa

secretos-escanear: ## gitleaks sobre el historial
	gitleaks detect --source . --config .gitleaks.toml --redact

## ---- Destrucción del laboratorio (sin recursos facturables) ----
down:
	-kind delete cluster --name logiandes
	-cd messaging && docker compose down --volumes
	-cd storage && docker compose down --volumes
	-cd data && docker compose down --volumes

## ---- Infraestructura en la nube (Tarea 2, OpenTofu) ----
infra-validar:
	tofu fmt -check -recursive infra && tofu -chdir=$(DEV) validate
infra-plan:
	tofu -chdir=$(DEV) plan -out=dev.tfplan
infra-apply:
	tofu -chdir=$(DEV) apply dev.tfplan
infra-destroy:
	tofu -chdir=$(DEV) destroy
