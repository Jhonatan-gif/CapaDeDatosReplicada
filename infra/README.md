# LogiAndes · Infraestructura base como código (Tarea 2)

Ruta **A · Nube pública (AWS us-east-1)**, coherente con ADR-0002 (multi-AZ) y ADR-0003 (región) de la Tarea 1.
Herramientas: OpenTofu ≥ 1.10, tflint, gitleaks, AWS CLI v2.

## Arquitectura desplegada

```mermaid
flowchart TB
  Internet((Internet)) -->|80/443| LB
  Admin([IP admin /32]) -->|22| BAS
  subgraph VPC["VPC 10.0.0.0/16 (módulo network)"]
    subgraph PUB["Públicas 10.0.1.0/24 (A) · 10.0.2.0/24 (B, solo ALB)"]
      BAS[Bastión]
      LB[HAProxy t3.micro<br/>health check /healthz]
    end
    subgraph APP["Privadas de app 10.0.11.0/24 (A) · 10.0.12.0/24 (B) — sin ruta 0.0.0.0/0"]
      A1[nodo-app-1-us-east-1a<br/>10.0.11.10:8080]
      A2[nodo-app-2-us-east-1b<br/>10.0.12.10:8080]
    end
    subgraph DATA["Datos 10.0.21.0/24 (A) · 10.0.22.0/24 (B) — aislada, NACL 5432"]
      PG[(Reservado PostgreSQL · Tarea 3)]
    end
    S3E[[VPC Gateway Endpoint S3<br/>solo repos AL2023]]
  end
  LB -->|8080| A1 & A2
  BAS -.->|22 ProxyJump| A1 & A2
  A1 & A2 -->|5432| PG
  A1 & A2 -.->|443 dnf| S3E
```

Diferencias respecto de la Figura 1 (justificadas en el informe):

| Cambio | Motivo |
|---|---|
| Subred de datos por zona (10.0.21.0/24 y 10.0.22.0/24) | El clúster PostgreSQL de la Tarea 3 (Patroni, ADR-0002) necesita una réplica en otra AZ. |
| Segunda subred pública (10.0.2.0/24) | Solo la usa el ALB opcional, que exige dos AZ. |
| Sin NAT Gateway; endpoint de gateway de S3 | Los nodos privados instalan paquetes desde los repositorios de AL2023 (servidos por S3) sin salida a Internet: costo USD 0 y se elimina el SPOF «NAT Gateway único» identificado en la Tarea 1. |
| Flujo adicional bastión → HAProxy 22/TCP | Administrar el balanceador sin exponer SSH a Internet. |
| HAProxy en una sola instancia | Es un SPOF aceptado para el laboratorio por costo; `lb_tipo = "alb"` lo elimina (ALB multi-AZ). |

## Estructura

```
infra/
├── bootstrap/            # bucket del estado (versionado, SSE, sin acceso público, solo TLS) + alerta de presupuesto
├── modules/
│   ├── network/          # VPC, subredes, rutas, endpoint S3, NACL de datos y grupos de seguridad (firewall.tf)
│   └── compute/          # nodos (for_each, IP fija), bastión, HAProxy o ALB, plantillas cloud-init
├── envs/dev/             # backend.tf, versions.tf, main.tf, variables.tf, outputs.tf, cloud-init.yaml, terraform.tfvars.example
└── scripts/              # monitor.sh, prueba-falla.sh, analizar-failover.py, evidencias-ssh.sh
```

## Procedimiento

```bash
# 0) Credenciales solo por entorno (nunca en el repositorio)
export AWS_PROFILE=logiandes            # o AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY
export TF_VAR_state_passphrase='<frase de 16+ caracteres, guárdala en tu gestor de contraseñas>'
export TF_VAR_email_alertas='<tu correo>'
ssh-keygen -t ed25519 -f ~/.ssh/logiandes_ed25519 -C "deploy@logiandes"

# 1) Bootstrap: bucket de estado + presupuesto (una sola vez; confirma el correo de AWS Budgets)
tofu -chdir=infra/bootstrap init && tofu -chdir=infra/bootstrap apply

# 2) Entorno dev con estado remoto, bloqueo y cifrado
cp infra/envs/dev/terraform.tfvars.example infra/envs/dev/terraform.tfvars   # editar admin_cidr
tofu -chdir=infra/envs/dev init -backend-config="bucket=$(tofu -chdir=infra/bootstrap output -raw bucket)"
make validar          # fmt -check, validate, tflint  → evidencias/*.txt
make plan && make apply
tofu -chdir=infra/envs/dev output -raw ssh_config >> ~/.ssh/config

# 3) Comprobaciones (espera ~2–3 min a que termine cloud-init)
export LB=$(tofu -chdir=infra/envs/dev output -raw lb_direccion)
for i in $(seq 6); do curl -s http://$LB/ | grep -o 'nodo-[a-z0-9-]*'; done   # alterna entre nodos
make evidencias-ssh   # contraseña y root rechazados, ProxyJump, reglas mínimas, /stats de HAProxy
make secretos         # gitleaks: debe terminar con "no leaks found"

# 4) Prueba de falla (≥ 3 min de observación + reincorporación)
make prueba-falla     # deja evidencias/<fecha>/evidencia-failover.log, resumen.txt, destroy/apply
# Repite con lb_reintentos = 0 para ver las fallas sin el redispatch de HAProxy (comparación para el análisis)

# 5) Al terminar la sesión
make destroy
```

### Evidencia del bloqueo del estado
Con un `tofu apply` esperando confirmación en una terminal, ejecuta `tofu plan` en otra: debe fallar con
`Error acquiring the state lock` y mostrar el objeto `dev/infra.tfstate.tflock`. Además:
`aws s3 ls s3://<bucket>/dev/` y `aws s3 cp s3://<bucket>/dev/infra.tfstate - | head -c 300`
(el contenido aparece cifrado: `"encrypted_data"`, `"encryption_version"`).

### Evidencia de la detección en HAProxy
`ssh -J logiandes-bastion deploy@<haproxy_ip_privada> 'sudo journalctl -u haproxy --since "-15min" | grep -E "DOWN|UP"'`
muestra la hora exacta en que el health check retiró y reincorporó el nodo.

## Parámetros de detección

Tiempo teórico de retiro = `interval × unhealthy_threshold` (+ hasta `timeout` del último chequeo).
Valor por defecto: 10 s × 2 = 20 s (< 30 s). La validación de la variable `health_check` impide superar 30 s.

## Costos (Ruta A)
Se despliegan cuatro t3.micro (bastión, HAProxy y dos nodos). La capa gratuita clásica cubre 750 h/mes en total, es decir, una sola instancia encendida todo el mes; con cuatro encendidas solo alcanza para unas 187 h, por eso hay que destruir el entorno al terminar cada sesión (en cuentas nuevas aplican créditos; revisa las condiciones vigentes). Cada IPv4 pública (bastión y HAProxy) se factura por hora. El endpoint de gateway de S3 no tiene costo. El ALB opcional sí lo tiene. Ejecuta `make destroy` al terminar.

## Solución de problemas
- `tflint --init` falla por la versión del plugin AWS: actualiza `version` en `infra/.tflint.hcl` a la última publicada.
- Un nodo no responde tras el apply: `ssh <nodo> 'sudo cat /var/log/cloud-init-output.log | tail -50'`.
  Si `dnf` no alcanza los repositorios, revisa la política del endpoint de S3 (`modules/network/main.tf`).
