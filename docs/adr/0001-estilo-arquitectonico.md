# ADR-0001: Adoptar una arquitectura basada en servicios con núcleo de monolito modular

Estado: Aceptado      Fecha: 2026-12-01

## Contexto

LogiAndes necesita registrar pedidos 24/7, despachar rutas, rastrear unos 250 vehículos en tiempo real y emitir comprobantes electrónicos ante el SRI. Las características prioritarias son disponibilidad (C1), recuperabilidad (C2) y elasticidad de la ingesta de rastreo (C3); también pesan la eficiencia de costos (C8) y un equipo de TI pequeño (supuesto: cuatro personas). Las cargas son heterogéneas:

- **Pedidos y despacho**: transaccionales, con consistencia fuerte y volumen moderado (≈ 2 500 pedidos/día; pico 3×). SLO-1: 99,9 %.
- **Rastreo**: escritura continua de alta frecuencia (≈ 17 posiciones/s en promedio y 50/s en pico) con requisito de frescura (p95 ≤ 10 s). Su perfil de escalado es distinto del resto.
- **Facturación electrónica**: depende de un tercero (SRI) con disponibilidad fuera de control; debe ser asíncrona e idempotente.

Richards y Ford (2020) recomiendan elegir el estilo a partir de las características priorizadas y del número de cuantos arquitectónicos: aquí hay al menos tres cuantos con necesidades distintas de escalado y de tolerancia a fallos.

## Alternativas consideradas

1. **Monolito modular único** (un solo desplegable). Ventajas: simplicidad operativa, transacciones locales, el menor costo y una curva de aprendizaje baja. Desventajas: un solo cuanto. Un pico de rastreo o un bloqueo en las llamadas al SRI degrada también el registro de pedidos (falla correlacionada), y no se puede escalar el rastreo por separado.
2. **Microservicios** (8–10 servicios, base de datos por servicio). Ventajas: escalado y despliegue independientes y aislamiento fino de fallos. Desventajas: la complejidad operativa es desproporcionada para el equipo (malla de servicios, trazado distribuido, sagas y consistencia eventual en pedidos), su costo es mayor y la disponibilidad compuesta de cadenas síncronas largas resulta menor.
3. **Arquitectura basada en servicios** (seleccionada): tres servicios de grano grueso (API Core como monolito modular con los módulos Pedidos, Despacho, Clientes y Facturación-dominio; Servicio de rastreo; Worker de facturación) que se comunican por HTTPS y por una cola (SQS), con base de datos transaccional compartida por esquemas y almacén propio para el rastreo. Ventajas: separa los cuantos con perfiles distintos, mantiene transacciones ACID en pedidos y su costo y operación son acordes al equipo. Desventajas: la base transaccional es compartida (acoplamiento por datos) y requiere disciplina de límites entre módulos.

## Decisión

Adoptaremos una **arquitectura basada en servicios** con tres unidades desplegables: (a) **API Core**, monolito modular en Spring Boot 3 con Spring Modulith; (b) **Servicio de rastreo**, independiente y escalable horizontalmente; y (c) **Worker de facturación electrónica**, consumidor asíncrono de la cola. La integración Core → facturación usará el patrón *transactional outbox* para garantizar la entrega al menos una vez; el worker será idempotente (clave de acceso del comprobante como clave natural).

## Consecuencias

- (+) Un fallo o pico en rastreo o en el SRI no afecta el registro de pedidos (aislamiento de cuantos), lo que hace alcanzable el SLO-1 de 99,9 %.
- (+) El rastreo escala por separado (C3) sin sobredimensionar el Core (C8).
- (+) Los módulos del Core podrán extraerse a servicios si la carga lo justifica, porque sus límites ya están verificados.
- (−) La base transaccional compartida es un punto de acoplamiento: un cambio de esquema afecta al Core y al worker. Se mitiga con esquemas separados por módulo y migraciones versionadas (Flyway).
- (−) La consistencia entre el pedido y el comprobante es eventual (segundos o minutos), aceptable para el negocio.
- (−) El patrón outbox añade una tabla y un publicador que deben vigilarse (antigüedad máxima del outbox < 60 s).

## Cumplimiento

- **Función de aptitud de modularidad**: prueba `ApplicationModules.verify()` de Spring Modulith en CI. El *build* falla si un módulo accede a clases internas de otro.
- **Función de aptitud de independencia**: el Servicio de rastreo se despliega sin redeplegar el Core (verificado en el pipeline).
- **Prueba de caos**: detener el worker y bloquear la salida al SRI durante 30 min; el SLO-1 de pedidos no debe consumir presupuesto de error.
- **Revisión**: al cierre de la Tarea 3 se revisa si el acoplamiento por la base compartida exige separar el esquema de facturación.
