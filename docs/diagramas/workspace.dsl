/*
 * LogiAndes — Modelo C4 como código (Structurizr DSL)
 * Autor: Jhonatan Tipan · Tarea 1 · Diplomado en Infraestructura y Arquitectura Cloud (UDLA)
 * Fuente única de verdad de las vistas C4. Exportación: ver docs/diagramas/README.md
 * Etiquetas de fiabilidad:
 *   "Redundante" = componente con al menos dos instancias en zonas de disponibilidad distintas
 *   "SPOF"       = punto único de falla que permanece en la línea base (ver revisión Well-Architected)
 */
workspace "LogiAndes" "Plataforma logística en la nube — línea base de arquitectura (Tarea 1)" {

    !identifiers hierarchical

    model {
        cliente   = person "Cliente corporativo" "Empresa que registra pedidos de envío y consulta su estado y sus comprobantes."
        conductor = person "Conductor" "Reporta ubicación, recolecciones y entregas (prueba de entrega) desde la app móvil."
        operador  = person "Operador de despacho" "Planifica y asigna rutas y vehículos; atiende incidencias."

        sri    = softwareSystem "SRI — Facturación electrónica" "Servicios web de recepción y autorización de comprobantes electrónicos." "Externo"
        pagos  = softwareSystem "Pasarela de pagos" "Procesa cobros con tarjeta y transferencias de clientes de contado." "Externo"
        mapas  = softwareSystem "Proveedor de mapas y geocodificación" "Geocodifica direcciones y calcula rutas y tiempos estimados." "Externo"
        correo = softwareSystem "Servicio de correo (Amazon SES)" "Envía notificaciones y el RIDE de los comprobantes a los clientes." "Externo"

        logiandes = softwareSystem "Plataforma logística LogiAndes" "Gestiona pedidos, despacho, rastreo en tiempo real y facturación electrónica." {

            portal = container "Portal web" "SPA para clientes corporativos y operadores de despacho; servida desde S3 + CloudFront." "React 18 / TypeScript" "Web,Redundante"
            app    = container "App del conductor" "Captura GPS cada 15 s, guarda posiciones sin conexión (store-and-forward) y registra la prueba de entrega." "Android / Kotlin + SQLite" "Movil"
            idp    = container "Proveedor de identidad" "Autenticación OIDC, MFA para operadores y emisión de JWT." "Amazon Cognito" "Gestionado,Redundante"
            alb    = container "Balanceador de carga" "Termina TLS y reparte tráfico HTTPS entre zonas." "AWS ALB + AWS WAF" "Gestionado,Redundante"

            core = container "API Core (monolito modular)" "Módulos Pedidos, Despacho, Clientes y Facturación (dominio). Publica eventos vía outbox." "Java 21 / Spring Boot 3 + Spring Modulith · EC2 ASG (2 AZ)" "Redundante"
            rastreo = container "Servicio de rastreo" "Ingiere posiciones (MQTT y HTTPS de respaldo), calcula la ETA y expone la última posición." "Go 1.22 · EC2 ASG (2 AZ)" "Redundante"
            broker = container "Broker MQTT" "Recibe telemetría de los conductores con QoS 1." "Eclipse Mosquitto 2 · 1 instancia EC2" "SPOF"
            factura = container "Worker de facturación electrónica" "Genera XML, firma XAdES-BES, transmite al SRI con reintentos y produce el RIDE." "Java 21 · 2 consumidores (2 AZ)" "Redundante"
            cola = container "Cola de eventos" "Desacopla Core de facturación y notificaciones; incluye cola de mensajes fallidos (DLQ)." "Amazon SQS" "Gestionado,Redundante,Cola"

            bdtx = container "Base de datos transaccional" "Pedidos, clientes, rutas, estado de comprobantes y outbox." "PostgreSQL 16 · primario + réplica en espera (Patroni)" "BaseDatos,Redundante"
            bdgps = container "Base de datos de rastreo" "Histórico de posiciones particionado por tiempo (retención 90 días)." "PostgreSQL 16 + TimescaleDB · 1 nodo" "BaseDatos,SPOF"
            cache = container "Caché de última posición" "Posición y ETA vigentes por vehículo; reconstruible." "Valkey 7 · 1 nodo" "BaseDatos,SPOF"
            objetos = container "Almacén de objetos" "XML autorizados y RIDE (7 años, Object Lock), fotos y firmas de entrega, respaldos WAL." "Amazon S3 (versionado + CRR a us-east-2)" "BaseDatos,Gestionado,Redundante"
        }

        # Relaciones de contexto (nivel 1)
        cliente   -> logiandes "Crea pedidos, consulta estado y descarga comprobantes" "HTTPS"
        conductor -> logiandes "Reporta ubicación y entregas" "MQTT/TLS, HTTPS"
        operador  -> logiandes "Planifica y asigna rutas" "HTTPS"
        logiandes -> sri    "Transmite comprobantes y consulta autorizaciones" "SOAP/HTTPS"
        logiandes -> pagos  "Registra cobros y recibe confirmaciones" "HTTPS/REST + webhook"
        logiandes -> mapas  "Geocodifica y calcula rutas" "HTTPS/REST"
        logiandes -> correo "Envía notificaciones y RIDE" "HTTPS (API SES)"

        # Relaciones de contenedores (nivel 2)
        cliente   -> logiandes.portal "Usa" "HTTPS"
        operador  -> logiandes.portal "Usa" "HTTPS"
        conductor -> logiandes.app "Usa" "Táctil / GPS"

        logiandes.portal -> logiandes.idp "Inicia sesión (OIDC + PKCE)" "HTTPS"
        logiandes.app    -> logiandes.idp "Inicia sesión" "HTTPS"
        logiandes.portal -> logiandes.alb "Invoca la API" "HTTPS/JSON (JWT)"
        logiandes.app    -> logiandes.alb "Envía entregas y posiciones de respaldo" "HTTPS/JSON (JWT)"
        logiandes.app    -> logiandes.broker "Publica posiciones" "MQTT 3.1.1/TLS :8883"

        logiandes.alb -> logiandes.core    "Enruta /api/*" "HTTPS"
        logiandes.alb -> logiandes.rastreo "Enruta /tracking/*" "HTTPS"
        logiandes.rastreo -> logiandes.broker "Se suscribe a vehiculos/+/pos" "MQTT/TLS"

        logiandes.core -> logiandes.bdtx "Lee y escribe" "SQL/TLS :5432"
        logiandes.core -> logiandes.cola "Publica eventos (outbox)" "HTTPS (API SQS)"
        logiandes.core -> logiandes.objetos "Guarda fotos de entrega (URL prefirmada)" "HTTPS (API S3)"
        logiandes.core -> logiandes.rastreo "Consulta posición y ETA" "HTTPS/JSON"
        logiandes.core -> mapas "Geocodifica y optimiza rutas (asíncrono, con caché)" "HTTPS/REST"
        logiandes.core -> pagos "Crea intención de cobro" "HTTPS/REST"
        pagos -> logiandes.core "Notifica el resultado del cobro" "Webhook HTTPS (firmado)"

        logiandes.rastreo -> logiandes.cache "Actualiza última posición" "RESP/TLS :6379"
        logiandes.rastreo -> logiandes.bdgps "Inserta posiciones por lotes" "SQL/TLS :5432"

        logiandes.factura -> logiandes.cola "Consume eventos de entrega" "HTTPS (API SQS)"
        logiandes.factura -> logiandes.bdtx "Actualiza estado del comprobante" "SQL/TLS :5432"
        logiandes.factura -> logiandes.objetos "Guarda XML autorizado y RIDE" "HTTPS (API S3)"
        logiandes.factura -> sri "Transmite y consulta autorización" "SOAP/HTTPS"
        logiandes.factura -> correo "Envía RIDE y XML al cliente" "HTTPS (API SES)"

        logiandes.bdtx  -> logiandes.objetos "Archiva WAL y respaldos base (pgBackRest)" "HTTPS (API S3)"
        logiandes.bdgps -> logiandes.objetos "Archiva WAL y respaldos base (pgBackRest)" "HTTPS (API S3)"
    }

    views {
        systemContext logiandes "Contexto" "Diagrama de contexto (C4 nivel 1) — Plataforma logística LogiAndes" {
            include *
            autoLayout tb
        }

        container logiandes "Contenedores" "Diagrama de contenedores (C4 nivel 2) — LogiAndes, línea base Tarea 1" {
            include *
            autoLayout lr
        }

        styles {
            element "Person" {
                shape Person
                background #1F3A5F
                color #ffffff
            }
            element "Software System" {
                background #7B1113
                color #ffffff
            }
            element "Externo" {
                background #8A8A8A
                color #ffffff
            }
            element "Container" {
                background #2F6690
                color #ffffff
            }
            element "BaseDatos" {
                shape Cylinder
            }
            element "Cola" {
                shape Pipe
            }
            element "Web" {
                shape WebBrowser
            }
            element "Movil" {
                shape MobileDevicePortrait
            }
            element "Redundante" {
                stroke #1B7F3B
                strokeWidth 6
            }
            element "SPOF" {
                background #B3261E
                stroke #000000
                border dashed
            }
        }
    }
}
