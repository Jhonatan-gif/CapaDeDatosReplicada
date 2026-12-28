---
title: "Documento de arquitectura y evaluación Well-Architected de la plataforma LogiAndes"
author: "Jhonatan Tipan"
lang: es-EC
---

# Documento de arquitectura y evaluación Well-Architected de la plataforma LogiAndes

## 1. Resumen del caso y alcance

LogiAndes es una empresa ecuatoriana de transporte de carga que atiende a clientes corporativos con flota propia. Su operación depende de cuatro capacidades: registrar pedidos de envío las 24 horas, asignar rutas desde la central de despacho, rastrear los vehículos en tiempo real y emitir comprobantes electrónicos autorizados por el Servicio de Rentas Internas (SRI). El problema que motiva este documento es que esas capacidades no comparten las mismas exigencias de disponibilidad, escalado y recuperación, de modo que una arquitectura que las trate por igual resulta frágil o costosa (Richards y Ford, 2020).

El objetivo es definir y justificar la línea base de la arquitectura en la nube, traducir las necesidades del negocio en características medibles y objetivos de servicio y de recuperación, y evaluarla con el AWS Well-Architected Framework (Amazon Web Services [AWS], s. f.-a) para priorizar sus riesgos. El alcance cubre las vistas C4 de contexto y contenedores, la revisión de cinco pilares y tres decisiones arquitectónicas. Quedan fuera el diseño de componentes, la estimación detallada de costos y la implementación, que se abordan en las tareas siguientes.

**Supuestos de dimensionamiento** (a validar con los datos del caso): unos 40 clientes corporativos, 250 conductores y 2 500 pedidos por día (≈ 75 000 al mes), con un pico de tres veces el promedio entre las 08:00 y las 18:00. Cada vehículo reporta su posición cada 15 s, lo que da ≈ 17 posiciones/s en promedio y ≈ 50/s en el pico. Se supone un comprobante por pedido entregado, un equipo de TI de cuatro personas y un presupuesto de infraestructura de hasta USD 700 al mes.

## 2. Requisitos y características arquitectónicas

Los requisitos funcionales principales son: (RF1) registrar y consultar pedidos por el portal o por API; (RF2) planificar y asignar rutas con geocodificación externa; (RF3) recibir posiciones y pruebas de entrega desde la app del conductor; (RF4) mostrar la ubicación y el tiempo estimado de llegada (ETA) al cliente; (RF5) emitir, transmitir y conservar los comprobantes electrónicos; y (RF6) registrar cobros mediante una pasarela de pagos. Las preocupaciones del negocio son no perder pedidos ni comprobantes, mantener la confianza del cliente con un rastreo fiable, cumplir con el SRI y con la Ley Orgánica de Protección de Datos Personales (LOPDP, 2021) y contener el costo con un equipo pequeño. Estas preocupaciones remiten a la fiabilidad, la escalabilidad y la mantenibilidad que Kleppmann (2017) identifica como centrales en los sistemas intensivos en datos. La Tabla 1 las traduce en ocho características priorizadas siguiendo el método de Richards y Ford (2020). Las tres prioritarias (C1–C3) orientan el estilo arquitectónico (ADR-0001) y la estrategia de recuperación (ADR-0002).

::: {custom-style="Tabla numero"}
Tabla 1
:::

::: {custom-style="Tabla titulo"}
Características arquitectónicas priorizadas de LogiAndes
:::

| N.º | Característica | Origen (necesidad de negocio) | E/I | Métrica | Objetivo | Traza |
|---|---|---|---|---|---|---|
| **1** | **Disponibilidad** | Registro de pedidos 24/7; un pedido rechazado se va a la competencia | E | Solicitudes exitosas / válidas (API de pedidos) | ≥ 99,9 % mensual | SLO-1, ADR-0002 |
| **2** | **Recuperabilidad** | No perder pedidos ni comprobantes con valor tributario | I | RTO y RPO medidos en simulacro | BD transaccional: RTO ≤ 15 min, RPO ≤ 1 min (AZ) | Tabla 3, R-04 |
| **3** | **Elasticidad** | Picos de rastreo en horario laboral y crecimiento de la flota | I | Posiciones/s sostenidas sin violar SLO-2 | ≥ 50 posiciones/s (3× promedio) | SLO-2, R-13 |
| 4 | Rendimiento (frescura) | El cliente ve dónde está su envío | E | Tiempo desde la captura GPS hasta su visualización en el portal | p95 ≤ 10 s | SLO-2 |
| 5 | Seguridad y privacidad | LOPDP: datos de clientes, destinatarios y GPS de conductores | I | % de almacenes cifrados (KMS) y con TLS ≥ 1.2; hallazgos críticos abiertos | 100 %; 0 críticos > 7 días | R-08, R-09 |
| 6 | Auditabilidad tributaria | Transmisión inmediata al SRI y conservación por 7 años | E | Comprobantes transmitidos ≤ 5 min; % recuperables e íntegros | 99,5 %; 100 % por 7 años | SLO-3, Tabla 3 |
| 7 | Tolerancia a fallos de terceros | El SRI, los mapas o los pagos no deben detener los pedidos | I | % de pedidos aceptados durante la caída de un tercero | 100 % (degradación elegante) | ADR-0001, R-06 |
| 8 | Eficiencia de costos | Presupuesto limitado y equipo pequeño | E | Costo mensual de infraestructura / pedidos | ≤ USD 0,01 por pedido (≤ USD 700/mes) | R-15, R-16 |

::: {custom-style="Nota tabla"}
*Nota.* C1–C8 designan las características por su prioridad. E = explícita (declarada por el negocio); I = implícita (inferida del dominio). La columna Traza remite al SLO, la tabla, el riesgo (R-xx) o el ADR que la verifica. La observabilidad se trata como característica operativa transversal (R-17). Elaboración propia con el método de Richards y Ford (2020).
:::

## 3. Objetivos de servicio y recuperación

Cada SLI se define como la proporción de eventos buenos sobre eventos válidos en una ventana móvil de 30 días, y el presupuesto de error es el complemento del SLO (Beyer et al., 2016). La Tabla 2 presenta los objetivos de los cuatro servicios principales.

::: {custom-style="Tabla numero"}
Tabla 2
:::

::: {custom-style="Tabla titulo"}
Indicadores y objetivos de nivel de servicio por servicio principal
:::

| ID | Servicio | SLI (fórmula) | SLO y ventana | Presupuesto de error |
|---|---|---|---|---|
| SLO-1 | API de pedidos | Respuestas no-5xx con latencia < 400 ms / solicitudes válidas | 99,9 % · 30 días | 0,1 % ≈ 43,2 min/mes |
| SLO-2 | Rastreo | Posiciones visibles en el portal ≤ 10 s tras su captura / posiciones recibidas | 99,0 % · 30 días (99,5 % tras T2) | 1 % ≈ 7,2 h/mes |
| SLO-3 | Facturación electrónica | Comprobantes firmados y transmitidos al SRI ≤ 5 min tras la entrega / comprobantes emitidos (*) | 99,5 % · 30 días | 0,5 % ≈ 375 comprobantes/mes |
| SLO-4 | Portal web | Cargas de página y consultas de estado exitosas en < 2 s / total (sondas sintéticas + RUM) | 99,5 % · 30 días | 0,5 % ≈ 3,6 h/mes |

::: {custom-style="Nota tabla"}
*Nota.* (*) Se excluyen del denominador los intentos durante indisponibilidad del SRI confirmada por sus respuestas de error, porque esa dependencia está fuera del control de LogiAndes. Esos intentos se registran como SLI de dependencia, con alerta propia. Desde 2026 la normativa exige transmitir los comprobantes en el momento de su emisión (Edicom Group, s. f.). RUM = monitoreo de usuarios reales. Elaboración propia.
:::

**Coherencia con la disponibilidad compuesta.** Ningún SLO puede superar el producto de la disponibilidad de sus dependencias críticas en serie; en paralelo, la indisponibilidad combinada es el producto de las indisponibilidades. Se usaron los compromisos publicados por AWS: 99,99 % para el ALB y para EC2 desplegado en dos o más AZ, y 99,5 % para una instancia EC2 individual (AWS, s. f.-c). Para PostgreSQL con Patroni se estimó 99,95 %, equivalente al compromiso Multi-AZ de bases de datos gestionadas. Con esos valores:

- **SLO-1**: A = 0,9999 (ALB) × \[1 − 0,005²\] (2 instancias del Core) × 0,9995 (PostgreSQL HA) ≈ **99,937 % ≥ 99,9 %**. La validación de JWT es local (claves públicas en caché), así que el proveedor de identidad no está en la ruta crítica de cada solicitud.
- **SLO-2**: la ingesta tiene dos rutas en paralelo (MQTT y HTTPS de respaldo), con A ≈ 99,987 %, pero la caché Valkey de un solo nodo (99,5 %) la limita a **≈ 99,49 %**. Por eso el SLO inicial es 99,0 % y sube a 99,5 % cuando la Tarea 2 elimine ese SPOF (R-02).
- **SLO-3**: SQS (99,9 %) × 2 consumidores (≈ 100 %) × PostgreSQL (99,95 %) × S3 (99,9 %) ≈ **99,75 % ≥ 99,5 %**. Con un solo consumidor el valor caería a 99,25 %, lo que justificó desplegar dos.
- **SLO-4**: CloudFront (99,9 %) × S3 (99,9 %) × API (99,937 %) ≈ **99,74 % ≥ 99,5 %**.

Los objetivos de recuperación de la Tabla 3 distinguen la falla de una zona de disponibilidad (AZ) del desastre regional, porque ambos escenarios tienen probabilidad y costo de mitigación diferentes (AWS, s. f.-b).

::: {custom-style="Tabla numero"}
Tabla 3
:::

::: {custom-style="Tabla titulo"}
Objetivos de recuperación por almacén de datos
:::

| Almacén | RTO (AZ / región) | RPO (AZ / región) | Justificación por impacto en el negocio |
|---|---|---|---|
| BD transaccional (PostgreSQL: pedidos, clientes, estado de comprobantes) | ≤ 15 min / ≤ 4 h | ≤ 1 min / ≤ 15 min | Perder 1 min en el pico equivale a ≈ 5 pedidos que pueden recapturarse con el cliente; más tiempo genera entregas fallidas y reclamos. 15 min protege el presupuesto del SLO-1. |
| BD de rastreo (TimescaleDB: histórico de posiciones) | ≤ 1 h / ≤ 8 h | ≤ 15 min / ≤ 24 h | Es evidencia secundaria (la prueba de entrega está en S3) y la app guarda 24 h de posiciones sin conexión, por lo que la pérdida efectiva es menor. |
| Caché de última posición (Valkey) | ≤ 15 min / ≤ 8 h | No aplica | Se reconstruye en ≤ 30 s con las nuevas posiciones; su caída degrada el SLO-2 pero no pierde datos. |
| Almacén de objetos (S3: XML y RIDE, fotos de entrega, respaldos WAL) | ≤ 1 h / ≤ 4 h | 0 / ≤ 15 min | Los comprobantes deben conservarse 7 años (Edicom Group, s. f.); se usan versionado, Object Lock y replicación entre regiones. |

::: {custom-style="Nota tabla"}
*Nota.* AZ = falla de una zona de disponibilidad en us-east-1; región = pérdida de us-east-1 con recuperación en us-east-2 (ADR-0002, ADR-0003). Elaboración propia.
:::

## 4. Vistas de arquitectura (C4)

Las vistas siguen el modelo C4 de Brown (s. f.) y se generan como código: `docs/diagramas/workspace.dsl` (Structurizr DSL) es la única fuente; un script del repositorio lo convierte a C4-PlantUML conservando las etiquetas de fiabilidad, y PlantUML produce las imágenes.

### 4.1 Diagrama de contexto (nivel 1)

La Figura 1 completa el diagrama de referencia del caso. Se añaden el servicio de correo para enviar el RIDE y las notificaciones, la tecnología de cada relación y el webhook de retorno de la pasarela de pagos.

::: {custom-style="Figura numero"}
Figura 1
:::

::: {custom-style="Figura titulo"}
Diagrama de contexto de la plataforma LogiAndes
:::

![](diagramas/c4-contexto.png){width=15.5cm}

::: {custom-style="Nota tabla"}
*Nota.* Generado desde `docs/diagramas/workspace.dsl` con Structurizr CLI y C4-PlantUML. Elaboración propia.
:::

### 4.2 Diagrama de contenedores (nivel 2)

La Figura 2 descompone la plataforma en trece contenedores organizados en tres servicios desplegables (ADR-0001): la **API Core**, monolito modular con los módulos Pedidos, Despacho, Clientes y Facturación; el **Servicio de rastreo**, escalable por separado; y el **Worker de facturación**, desacoplado mediante SQS y el patrón *outbox*. Las decisiones estructurales del diagrama están respaldadas por ADR. La separación en tres servicios y la cola corresponden al ADR-0001. La réplica en espera con Patroni, el archivo de WAL y la replicación de S3 entre regiones corresponden al ADR-0002. Las dos AZ de us-east-1, los servicios gestionados de AWS y la retención de datos corresponden al ADR-0003.

Los elementos con **borde verde** son redundantes: el Core, el rastreo y el worker con al menos dos instancias en dos AZ; PostgreSQL con primario y réplica; y ALB, Cognito, SQS y S3 como servicios multi-AZ. Los elementos en **rojo con borde discontinuo** son los SPOF que permanecen: el broker MQTT, mitigado en parte por la ruta HTTPS de respaldo, la BD de rastreo y la caché Valkey. Además, en la red existe un NAT Gateway único (R-05), que no aparece en el nivel C4 de contenedores. La ruta de los pedidos no depende de forma síncrona de mapas, pagos ni SRI, lo que materializa la característica C7: la geocodificación y la facturación son asíncronas, y el cobro se confirma por webhook.

::: {custom-style="Figura numero"}
Figura 2
:::

::: {custom-style="Figura titulo"}
Diagrama de contenedores de LogiAndes con redundancia y puntos únicos de falla
:::

![](diagramas/c4-contenedores.png){width=14.6cm}

::: {custom-style="Nota tabla"}
*Nota.* Borde verde = redundante; rojo con borde discontinuo = punto único de falla (SPOF) que permanece en la línea base. Generado desde `workspace.dsl`. Elaboración propia.
:::

## 5. Revisión Well-Architected

**Método.** Se aplicó la lista de verificación de la Guía de laboratorio 1, organizada según las preguntas del AWS Well-Architected Framework (AWS, s. f.-a), a los cinco pilares exigidos. Como aún no hay carga desplegada, se evaluó el diseño y cada práctica se marcó como implementada en el diseño, parcial o ausente. Un hallazgo es de **riesgo alto (HRI)** cuando puede causar por sí solo el incumplimiento de un SLO, RTO o RPO de la sección 3, una pérdida de datos irrecuperable o una exposición de datos personales o tributarios con efecto legal, con probabilidad media o alta en 12 meses. Es de **riesgo medio (MRI)** cuando degrada la eficiencia, el costo o la respuesta sin provocar por sí solo esos efectos.

**Resultados.** Se identificaron 19 hallazgos: 8 HRI y 11 MRI. La fiabilidad concentra la mayoría (5 HRI y 2 MRI), seguida de seguridad (2 y 3), excelencia operativa (1 y 2), eficiencia del rendimiento (0 y 2) y optimización de costos (0 y 2). La Tabla 4 detalla los riesgos altos y la Tabla 5 resume los medios; el registro completo está en `docs/revision-well-architected.md`.

::: {custom-style="Tabla numero"}
Tabla 4
:::

::: {custom-style="Tabla titulo"}
Riesgos altos (HRI) de la revisión Well-Architected
:::

| ID | Pilar | Hallazgo | Acción de mejora | Tarea |
|---|---|---|---|---|
| R-01 | Fiabilidad | BD de rastreo en un solo nodo, sin réplica | Réplica en streaming + WAL continuo a S3 (pgBackRest) | T3 |
| R-02 | Fiabilidad | Caché Valkey de un nodo; limita el SLO-2 a ≈ 99,49 % | Réplica + Sentinel en 2 AZ; lectura de respaldo desde la BD de rastreo | T2 |
| R-03 | Fiabilidad | Broker MQTT en una instancia | Dos brokers tras un NLB o clúster EMQX | T2 |
| R-04 | Fiabilidad | Conmutación y restauración nunca probadas; RTO/RPO no demostrados | Prueba de caos del primario + simulacro PITR mensual | T3 y T4 |
| R-07 | Fiabilidad | Recuperación regional sin IaC probada ni runbook | Terraform parametrizado por región + runbook ensayado | T2 y T4 |
| R-08 | Seguridad | Datos personales sin clasificación ni retención bajo la LOPDP | Clasificación, retención GPS de 90 días, cifrado KMS, DPA con AWS | T3 |
| R-09 | Seguridad | Certificado de firma (.p12) y secretos sin gestor | Secrets Manager + KMS, rotación y mínimo privilegio | T2 |
| R-17 | Excelencia operativa | SLI no instrumentados ni alertas de consumo del presupuesto | Prometheus + Grafana con alertas de consumo en múltiples ventanas | T2 |

::: {custom-style="Nota tabla"}
*Nota.* T2 = infraestructura redundante; T3 = capa de datos replicada; T4 = recuperación y resiliencia (supuesto, a confirmar con el sílabo). Elaboración propia.
:::

::: {custom-style="Tabla numero"}
Tabla 5
:::

::: {custom-style="Tabla titulo"}
Riesgos medios (MRI) de la revisión Well-Architected
:::

| ID | Pilar | Hallazgo | Acción de mejora | Tarea |
|---|---|---|---|---|
| R-05 | Fiabilidad | NAT Gateway único | NAT por AZ o *endpoints* de VPC | T2 |
| R-06 | Fiabilidad | Terceros sin cortocircuito ni límites de reintento | Timeouts, *backoff* con *jitter*, *circuit breaker*, DLQ | T4 |
| R-10 | Seguridad | Sin WAF ni límite de tasa | AWS WAF + limitación por cliente | T2 |
| R-11 | Seguridad | Acceso por SSH con llaves | SSM Session Manager, MFA, IAM mínimo | T2 |
| R-12 | Seguridad | Sin detección ni respuesta a incidentes | CloudTrail, GuardDuty, runbook | PF |
| R-13 | Rendimiento | Pico de 3× y p95 no validados | Pruebas de carga con k6 + escalado automático | T2 |
| R-14 | Rendimiento | Histórico GPS sin particionar ni comprimir | Hipertablas, compresión y retención | T3 |
| R-15 | Costos | Sin etiquetas ni presupuestos | Etiquetas obligatorias + AWS Budgets | T2 |
| R-16 | Costos | Cómputo sin dimensionamiento correcto | Graviton y Savings Plans tras 3 meses | PF |
| R-18 | Excelencia operativa | Despliegue manual sin reversión | CI/CD con despliegue progresivo | T2 |
| R-19 | Excelencia operativa | Sin runbooks ni postmortems | Plantillas y revisión sin culpables | PF |

::: {custom-style="Nota tabla"}
*Nota.* PF = Proyecto Final. Elaboración propia.
:::

**Plan de mejora.** La Tarea 2 cierra diez hallazgos (R-02, R-03, R-05, R-09, R-10, R-11, R-13, R-15, R-17 y R-18) e inicia la IaC (R-07); al cerrar R-02 y R-03, el SLO-2 sube a 99,5 %. La Tarea 3 cierra R-01, R-08 y R-14 e inicia R-04. La Tarea 4 completa R-04, R-06 y R-07, y el Proyecto Final cierra R-12, R-16 y R-19 con una nueva revisión comparativa. Cada riesgo alto tiene, así, una acción y una tarea asignadas.

## 6. Decisiones arquitectónicas

Las decisiones se documentan con el formato de Nygard (2011), ampliado con alternativas y criterios de cumplimiento. El texto completo está en `docs/adr/` y en el Anexo A.

**ADR-0001. Arquitectura basada en servicios con núcleo de monolito modular.** Se compararon un monolito modular único, microservicios y una arquitectura basada en servicios. El monolito único concentra un solo cuanto: un pico de rastreo o una espera ante el SRI degradaría el registro de pedidos. Los microservicios ofrecen aislamiento fino, pero su complejidad operativa y de consistencia excede a un equipo de cuatro personas y alarga las cadenas síncronas, lo que reduce la disponibilidad compuesta. Se adoptan tres servicios de grano grueso (Core, rastreo y facturación) con base transaccional compartida por esquemas y *outbox* hacia SQS. Se acepta como compensación el acoplamiento por datos y la consistencia eventual pedido-comprobante. El cumplimiento se verifica con `ApplicationModules.verify()` en CI y con una prueba de caos que bloquea el SRI sin afectar el SLO-1.

**ADR-0002. Alta disponibilidad multi-AZ con respaldo y restauración interregional por servicio.** Se evaluaron backup/restore puro, multi-AZ con backup/restore interregional, pilot light y warm standby o activo-activo. El backup/restore puro incumple el SLO-1 ante la caída de una AZ; pilot light y warm standby duplican la capa de datos para un RTO regional que el negocio no exige por debajo de 4 h. Se adopta Patroni (primario y réplica en dos AZ, etcd de tres miembros) junto con WAL continuo en S3 replicado a us-east-2, y una estrategia por servicio: la BD de rastreo queda en backup/restore y el portal con *failover* de origen en CloudFront. Se acepta un RPO de hasta 1 min por la replicación asíncrona, preferida a la síncrona, que con dos nodos bloquearía las escrituras. El cumplimiento se verifica con alertas de retraso de replicación > 30 s, una prueba de caos con conmutación ≤ 60 s y un simulacro PITR mensual.

**ADR-0003. Nube pública AWS en us-east-1 (dos AZ) con us-east-2 para recuperación.** Se compararon la infraestructura local, el modelo híbrido, São Paulo, la nueva región de Chile y us-east-1. Lo local y lo híbrido requieren inversión inicial y personal que no existen, y el sitio local seguiría siendo un SPOF. La región de Chile se abrió a clientes seleccionados, con disponibilidad general prevista para finales de 2026 (Amazon, s. f.), por lo que se reevaluará en 2027. Se elige us-east-1 por su catálogo y su costo, aceptando una latencia estimada de ≈ 100 ms (que se medirá) y datos fuera del país. Según la LOPDP (2021, art. 34), el acceso de un encargado para prestar un servicio no es una transferencia internacional, y la Superintendencia de Protección de Datos Personales (SPDP, 2026) reguló estas transferencias, de modo que se exige un DPA con AWS, cifrado con KMS, retención GPS de 90 días y Object Lock de siete años, sujetos a revisión legal. El cumplimiento se verifica con una SCP de regiones permitidas, reglas de AWS Config, `checkov` en CI y una sonda de latencia desde Quito.

## 7. Conclusiones y próximos pasos

La línea base cumple de forma coherente sus objetivos críticos: la API de pedidos alcanza una disponibilidad compuesta de ≈ 99,937 % frente a un SLO de 99,9 %, y la ruta de pedidos no depende de forma síncrona de terceros. La revisión Well-Architected confirma, sin embargo, ocho riesgos altos. Los más relevantes son tres SPOF en el rastreo, que obligan a fijar un SLO inicial de 99,0 %; los RTO y RPO aún no demostrados; la falta de instrumentación de los SLI; y la gestión de datos personales y del certificado de firma. Estos riesgos se abordarán en la Tarea 2 (redundancia de rastreo, red, secretos y observabilidad), la Tarea 3 (réplica de datos, retención y primera prueba de conmutación) y la Tarea 4 (simulacros de recuperación), y el Proyecto Final presentará este documento actualizado con los riesgos mitigados y una nueva revisión comparativa.

```{=openxml}
<w:p><w:r><w:br w:type="page"/></w:r></w:p>
```

# Referencias

::: {custom-style="Referencia"}
Amazon. (s. f.). *AWS to launch first cloud infrastructure region in Chile, investing more than \$4 billion*. Recuperado el 1 de diciembre de 2026, de https://www.aboutamazon.com/news/aws/aws-south-america-chile-region-launch
:::

::: {custom-style="Referencia"}
Amazon Web Services. (s. f.-a). *AWS Well-Architected Framework*. Recuperado el 1 de diciembre de 2026, de https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html
:::

::: {custom-style="Referencia"}
Amazon Web Services. (s. f.-b). *Disaster recovery of workloads on AWS: Recovery in the cloud* \[Documento técnico\]. Recuperado el 1 de diciembre de 2026, de https://docs.aws.amazon.com/whitepapers/latest/disaster-recovery-workloads-on-aws/disaster-recovery-options-in-the-cloud.html
:::

::: {custom-style="Referencia"}
Amazon Web Services. (s. f.-c). *Amazon Compute service level agreement*. Recuperado el 1 de diciembre de 2026, de https://aws.amazon.com/ec2-sla/
:::

::: {custom-style="Referencia"}
Beyer, B., Jones, C., Petoff, J. y Murphy, N. R. (Eds.). (2016). *Site reliability engineering: How Google runs production systems*. O'Reilly Media.
:::

::: {custom-style="Referencia"}
Brown, S. (s. f.). *The C4 model for visualising software architecture*. Recuperado el 1 de diciembre de 2026, de https://c4model.com
:::

::: {custom-style="Referencia"}
Edicom Group. (s. f.). *Factura electrónica y documentos de transporte en Ecuador*. Recuperado el 1 de diciembre de 2026, de https://edicomgroup.com/es/factura-electronica/ecuador
:::

::: {custom-style="Referencia"}
Kleppmann, M. (2017). *Designing data-intensive applications: The big ideas behind reliable, scalable, and maintainable systems*. O'Reilly Media.
:::

::: {custom-style="Referencia"}
Ley Orgánica de Protección de Datos Personales. (2021, 26 de mayo). Registro Oficial Quinto Suplemento n.º 459.
:::

::: {custom-style="Referencia"}
Nygard, M. (2011, 15 de noviembre). *Documenting architecture decisions*. Cognitect. https://cognitect.com/blog/2011/11/15/documenting-architecture-decisions
:::

::: {custom-style="Referencia"}
Richards, M. y Ford, N. (2020). *Fundamentals of software architecture: An engineering approach*. O'Reilly Media.
:::

::: {custom-style="Referencia"}
Superintendencia de Protección de Datos Personales. (2026). *Resolución n.º SPDP-SPD-2026-0004-R*. Registro Oficial Tercer Suplemento n.º 225, 13 de febrero de 2026.
:::
