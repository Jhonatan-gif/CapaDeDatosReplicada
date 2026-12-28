# Revisión Well-Architected — LogiAndes (línea base, Tarea 1)

Fecha: 2026-12-01 · Revisor: Jhonatan Tipan · Alcance: arquitectura de contenedores de `docs/diagramas/workspace.dsl`

## Método

Se evaluó la carga de trabajo con la lista de verificación de la Guía de laboratorio 1, organizada según las preguntas y buenas prácticas de los pilares del AWS Well-Architected Framework (Amazon Web Services [AWS], s. f.-a). Se cubren fiabilidad, seguridad, eficiencia del rendimiento, optimización de costos y excelencia operativa. La revisión se hizo sobre el diseño, porque aún no hay carga desplegada, así que cada práctica se marcó como *implementada en el diseño*, *parcial* o *ausente*.

**Criterio de clasificación**

- **Riesgo alto (HRI)**: la práctica ausente puede provocar por sí sola el incumplimiento de un SLO, RTO o RPO definido en la sección 3, la pérdida de datos no recuperables o una exposición de datos personales o tributarios con efecto legal, y su probabilidad en 12 meses es media o alta.
- **Riesgo medio (MRI)**: degrada la eficiencia, el costo o la capacidad de respuesta, o aumenta la probabilidad de un incidente sin causar por sí sola el incumplimiento anterior.

**Supuesto de planificación del curso**: Tarea 2 = infraestructura redundante; Tarea 3 = capa de datos replicada; Tarea 4 = pruebas de recuperación y resiliencia; PF = Proyecto Final (operación, seguridad y costos). Las asignaciones de las Tareas 4 y PF se ajustarán cuando el sílabo detalle esas tareas.

## Registro de riesgos

| ID | Pilar | Hallazgo | Riesgo | Acción de mejora | Tarea |
|---|---|---|---|---|---|
| R-01 | Fiabilidad | BD de rastreo en un solo nodo, sin réplica (SPOF) | Alto | Réplica en streaming + WAL continuo a S3 (pgBackRest) | T3 |
| R-02 | Fiabilidad | Caché Valkey de un nodo; con ella la disponibilidad compuesta del rastreo es 99,49 % (< 99,5 %) | Alto | Réplica + Sentinel en 2 AZ; lectura de respaldo desde la BD de rastreo | T2 |
| R-03 | Fiabilidad | Broker MQTT en una instancia (SPOF parcialmente mitigado con HTTPS de respaldo) | Alto | Dos brokers tras un NLB con sesiones persistentes, o clúster EMQX | T2 |
| R-04 | Fiabilidad | Conmutación por error y restauración nunca probadas; RTO/RPO no demostrados | Alto | Prueba de caos del primario y simulacro PITR mensual con métricas | T3 y T4 |
| R-05 | Fiabilidad | Un solo NAT Gateway: si cae su AZ, se pierde la salida a SRI, mapas y pagos | Medio | NAT por AZ o *endpoints* de VPC para S3/SQS + NAT redundante | T2 |
| R-06 | Fiabilidad | Llamadas a terceros sin cortocircuito ni límites de reintento | Medio | Timeouts, reintentos con *backoff* y *jitter*, *circuit breaker* (Resilience4j), DLQ | T4 |
| R-07 | Fiabilidad | Recuperación regional sin IaC probada ni runbook | Alto | Terraform parametrizado por región + runbook de DR ensayado | T2 y T4 |
| R-08 | Seguridad | Datos personales (clientes, destinatarios, GPS de conductores) sin clasificación ni retención definida bajo la LOPDP | Alto | Inventario y clasificación de datos, retención GPS de 90 días, cifrado KMS, DPA con AWS | T3 |
| R-09 | Seguridad | Certificado de firma electrónica (.p12) y secretos sin gestor de secretos | Alto | AWS Secrets Manager + KMS, rotación y acceso solo del rol del worker | T2 |
| R-10 | Seguridad | API pública sin WAF ni límite de tasa por cliente | Medio | AWS WAF (reglas gestionadas) + limitación por cliente en el ALB o la aplicación | T2 |
| R-11 | Seguridad | Acceso administrativo por SSH con llaves | Medio | SSM Session Manager, MFA y roles IAM de mínimo privilegio | T2 |
| R-12 | Seguridad | Sin detección de amenazas ni plan de respuesta a incidentes | Medio | CloudTrail multirregión, GuardDuty y runbook de incidentes | PF |
| R-13 | Rendimiento | Pico de 3× y p95 < 400 ms no validados con carga | Medio | Pruebas de carga con k6 y escalado automático por CPU y latencia | T2 |
| R-14 | Rendimiento | Histórico GPS (≈ 0,7 M filas/día) sin particionamiento ni compresión | Medio | Hipertablas de TimescaleDB, compresión > 7 días, retención 90 días | T3 |
| R-15 | Costos | Sin etiquetas ni presupuestos con alertas | Medio | Etiquetas obligatorias (proyecto, entorno, servicio) y AWS Budgets al 80 % | T2 |
| R-16 | Costos | Cómputo bajo demanda sin dimensionamiento correcto | Medio | Instancias Graviton, revisión de tamaño y Savings Plans tras 3 meses | PF |
| R-17 | Excelencia operativa | SLI no instrumentados; sin alertas de tasa de consumo del presupuesto | Alto | Prometheus + Grafana (o CloudWatch) con SLI y alertas de consumo en múltiples ventanas | T2 |
| R-18 | Excelencia operativa | Despliegues manuales, sin CI/CD ni reversión | Medio | GitHub Actions con despliegue progresivo y reversión automática | T2 |
| R-19 | Excelencia operativa | Sin runbooks ni postmortems sin culpables | Medio | Plantillas en el repositorio y revisión tras cada incidente | PF |

## Resumen por pilar

| Pilar | HRI | MRI | Total |
|---|---|---|---|
| Fiabilidad | 5 | 2 | 7 |
| Seguridad | 2 | 3 | 5 |
| Eficiencia del rendimiento | 0 | 2 | 2 |
| Optimización de costos | 0 | 2 | 2 |
| Excelencia operativa | 1 | 2 | 3 |
| **Total** | **8** | **11** | **19** |

## Plan de mejora

1. **Tarea 2 (infraestructura redundante)**: R-02, R-03, R-05, R-09, R-10, R-11, R-13, R-15, R-17, R-18 e inicio de R-07 (IaC). Al cerrar R-02 y R-03, el SLO de rastreo sube de 99,0 % a 99,5 %.
2. **Tarea 3 (capa de datos replicada)**: R-01, R-08, R-14 e inicio de R-04 (prueba de conmutación).
3. **Tarea 4 (recuperación y resiliencia)**: R-04 (simulacro PITR), R-06 y R-07 (ensayo de DR regional).
4. **Proyecto Final**: R-12, R-16 y R-19; nueva revisión Well-Architected comparando HRI y MRI con esta línea base.
