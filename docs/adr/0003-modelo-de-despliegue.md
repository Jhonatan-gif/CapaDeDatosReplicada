# ADR-0003: Desplegar en nube pública AWS, región us-east-1 en dos zonas, con us-east-2 como región de recuperación

Estado: Aceptado      Fecha: 2026-12-01

## Contexto

LogiAndes opera en Ecuador, no tiene centro de datos propio y su equipo de TI es pequeño. Necesita elasticidad para el rastreo (C3), alta disponibilidad (C1), costos acotados (C8) y cumplimiento de la Ley Orgánica de Protección de Datos Personales (LOPDP) y de la conservación de comprobantes electrónicos durante siete años (C5, C6). No existe una región de AWS en Ecuador. AWS anunció una región en Chile con tres AZ y la abrió a clientes seleccionados, con disponibilidad general prevista para finales de 2026 (Amazon, s. f.). En Ecuador, el acceso de un encargado de tratamiento a datos personales para prestar un servicio no constituye una transferencia internacional (LOPDP, 2021, art. 34). Las transferencias internacionales están reguladas por la Resolución SPDP-SPD-2026-0004-R (Superintendencia de Protección de Datos Personales [SPDP], 2026). Este ADR no sustituye una revisión legal.

## Alternativas consideradas

1. **Infraestructura local o colocación en Quito**. Ventajas: residencia de datos en el país y latencia mínima. Desventajas: inversión inicial (CAPEX), sin elasticidad, redundancia física costosa (dos sitios) y un equipo insuficiente para operarla. Además, contradice la orientación del curso hacia la nube.
2. **Híbrido** (núcleo local + nube para rastreo y respaldo). Ventajas: los datos sensibles se quedan en el país. Desventajas: suma la complejidad de ambos mundos (VPN o Direct Connect, dos planos de operación), y el sitio local sigue siendo un SPOF.
3. **AWS sa-east-1 (São Paulo)**. Ventajas: región sudamericana con tres o más AZ. Desventajas: precios más altos que en us-east-1 y algunos servicios llegan más tarde; la ruta de red desde Ecuador no es necesariamente más corta que hacia Virginia.
4. **AWS Chile (Santiago)**. Ventajas: la más cercana a futuro. Desventajas: aún no está en disponibilidad general y el catálogo de servicios es inicial. Se reevaluará en 2027.
5. **AWS us-east-1 (Virginia del Norte) + us-east-2 (Ohio)** (seleccionada). Ventajas: el catálogo más amplio, precios más bajos y seis AZ disponibles; us-east-2 permite una recuperación interregional económica. Desventajas: latencia estimada de ≈ 100 ms desde Quito (por medir) y datos fuera del país, cuya gestión contractual se describe abajo.

## Decisión

Desplegaremos LogiAndes en **AWS us-east-1**, en **dos zonas de disponibilidad** (subredes públicas para ALB/NAT y privadas para cómputo y datos), con **us-east-2 como región de recuperación** solo para respaldos (ADR-0002). Toda la infraestructura se definirá como código (Terraform) en este repositorio. Para la residencia de datos: (a) AWS actuará como encargado de tratamiento bajo su anexo de procesamiento de datos (DPA); (b) los datos se cifrarán en reposo con claves de AWS KMS y en tránsito con TLS 1.2 o superior; (c) el histórico GPS de conductores se conservará 90 días (minimización); y (d) los comprobantes autorizados se conservarán siete años con S3 Object Lock en modo *compliance*. Para los laboratorios, la misma topología se reproducirá localmente con Docker Compose (PostgreSQL + Patroni, Valkey, Mosquitto y MinIO como sustituto de S3).

## Consecuencias

- (+) Hay elasticidad y servicios gestionados multi-AZ (ALB, SQS, S3, Cognito) sin CAPEX, lo que reduce la carga operativa.
- (+) La recuperación regional cuesta poco y la IaC hace reproducible el entorno.
- (+) La topología puede migrar a la región de Chile cuando esté disponible, porque la IaC está parametrizada por región.
- (−) La latencia de ≈ 100 ms se suma a cada solicitud; el SLI de 400 ms de la API la absorbe, pero debe medirse desde Quito con sondas sintéticas.
- (−) Los datos personales se almacenan fuera de Ecuador, lo que exige gestión contractual y una revisión legal periódica (riesgo R-08).
- (−) Existe dependencia del proveedor en los servicios gestionados (SQS, Cognito). Se mitiga con componentes de código abierto en el núcleo (PostgreSQL, Valkey, Mosquitto).
- (−) Un solo NAT Gateway (por costo) es un SPOF de salida a Internet hasta la Tarea 2 (riesgo R-05).

## Cumplimiento

- **Política de regiones**: una SCP de AWS Organizations deniega la creación de recursos fuera de us-east-1 y us-east-2.
- **Función de aptitud de IaC**: `terraform plan` en CI sin cambios fuera de código (detección de deriva semanal) y `checkov` sin hallazgos críticos.
- **Cifrado**: reglas de AWS Config `s3-bucket-server-side-encryption-enabled` y `encrypted-volumes` en estado conforme.
- **Latencia**: sonda sintética desde Quito; el p95 de ida y vuelta debe ser ≤ 150 ms. Si se supera de forma sostenida, se reevalúa la región.
- **Revisión**: en el primer trimestre de 2027 se reevalúa la región de Chile (disponibilidad general y servicios).
