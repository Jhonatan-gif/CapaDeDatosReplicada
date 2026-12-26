-- Tarea 5 · Tablas de cada servicio. Cada bloque se ejecuta con el rol dueño del
-- esquema (SET ROLE), de modo que las tablas pertenecen al servicio.
\set ON_ERROR_STOP on
SET client_min_messages = warning;

-- Tablas comunes a todos los servicios (se crean en cada esquema):
--   outbox               eventos/comandos pendientes de publicar (patrón outbox transaccional)
--   mensajes_procesados  message_id ya aplicados (consumo idempotente)
--   mensajes_duplicados  registro de cada duplicado descartado (evidencia)
CREATE OR REPLACE FUNCTION public.logiandes_tablas_comunes(esquema text) RETURNS void
LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.outbox (
      id           bigserial PRIMARY KEY,
      message_id   uuid        NOT NULL UNIQUE,
      exchange     text        NOT NULL,
      routing_key  text        NOT NULL,
      tipo         text        NOT NULL,
      version      int         NOT NULL,
      saga_id      uuid,
      pedido_id    uuid,
      cuerpo       jsonb       NOT NULL,
      creado_en    timestamptz NOT NULL DEFAULT clock_timestamp(),
      enviado_en   timestamptz,
      publicaciones int        NOT NULL DEFAULT 0   -- veces publicado (>1 = reenvío at-least-once)
    );
    CREATE INDEX IF NOT EXISTS outbox_pendientes ON %1$I.outbox (id) WHERE enviado_en IS NULL;
    CREATE TABLE IF NOT EXISTS %1$I.mensajes_procesados (
      message_id    uuid PRIMARY KEY,
      tipo          text        NOT NULL,
      pedido_id     uuid,
      procesado_en  timestamptz NOT NULL DEFAULT clock_timestamp()
    );
    CREATE TABLE IF NOT EXISTS %1$I.mensajes_duplicados (
      id            bigserial PRIMARY KEY,
      message_id    uuid        NOT NULL,
      tipo          text        NOT NULL,
      redelivered   boolean     NOT NULL,
      detectado_en  timestamptz NOT NULL DEFAULT clock_timestamp()
    );
  $q$, esquema);
END $f$;

-- ---------------------------------------------------------------- pedidos
SET ROLE svc_pedidos;
SELECT public.logiandes_tablas_comunes('pedidos');
CREATE TABLE IF NOT EXISTS pedidos.pedidos (
  id             uuid PRIMARY KEY,
  cliente        text          NOT NULL,
  zona           text          NOT NULL,
  total          numeric(12,2) NOT NULL CHECK (total > 0),
  estado         text          NOT NULL CHECK (estado IN ('PENDIENTE','CONFIRMADO','CANCELADO')),
  motivo         text,
  creado_en      timestamptz   NOT NULL DEFAULT clock_timestamp(),
  actualizado_en timestamptz   NOT NULL DEFAULT clock_timestamp()
);
RESET ROLE;

-- ---------------------------------------------------------------- orquestador
SET ROLE svc_orquestador;
SELECT public.logiandes_tablas_comunes('orquestador');
-- Máquina de estados persistida de la SAGA (una fila por pedido)
CREATE TABLE IF NOT EXISTS orquestador.sagas (
  saga_id        uuid PRIMARY KEY,
  pedido_id      uuid NOT NULL UNIQUE,
  estado         text NOT NULL CHECK (estado IN (
                   'ASIGNANDO_VEHICULO','FACTURANDO','CONFIRMANDO','CONFIRMADO',
                   'COMPENSANDO_VEHICULO','CANCELANDO','CANCELADO')),
  datos          jsonb       NOT NULL,       -- cliente, zona, total
  vehiculo_id    text,
  factura_numero text,
  motivo         text,                      -- causa de la cancelación
  compensaciones text[]      NOT NULL DEFAULT '{}',
  iniciada_en    timestamptz NOT NULL DEFAULT clock_timestamp(),
  actualizada_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  terminada_en   timestamptz
);
CREATE INDEX IF NOT EXISTS sagas_activas ON orquestador.sagas (actualizada_en)
  WHERE estado NOT IN ('CONFIRMADO','CANCELADO');
-- Bitácora de transiciones (auditoría de la máquina de estados)
CREATE TABLE IF NOT EXISTS orquestador.saga_transiciones (
  id        bigserial PRIMARY KEY,
  saga_id   uuid        NOT NULL,
  desde     text,
  hacia     text        NOT NULL,
  causa     text        NOT NULL,
  en        timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS saga_transiciones_saga ON orquestador.saga_transiciones (saga_id);
RESET ROLE;

-- ---------------------------------------------------------------- rastreo
SET ROLE svc_rastreo;
SELECT public.logiandes_tablas_comunes('rastreo');
CREATE TABLE IF NOT EXISTS rastreo.vehiculos (
  id         text PRIMARY KEY,
  zona       text NOT NULL,
  capacidad  int  NOT NULL,
  asignados  int  NOT NULL DEFAULT 0 CHECK (asignados >= 0 AND asignados <= capacidad)
);
CREATE TABLE IF NOT EXISTS rastreo.asignaciones (
  id           bigserial PRIMARY KEY,
  pedido_id    uuid        NOT NULL,
  vehiculo_id  text        NOT NULL REFERENCES rastreo.vehiculos(id),
  estado       text        NOT NULL CHECK (estado IN ('ASIGNADA','LIBERADA')),
  asignada_en  timestamptz NOT NULL DEFAULT clock_timestamp(),
  liberada_en  timestamptz
);
CREATE INDEX IF NOT EXISTS asignaciones_pedido ON rastreo.asignaciones (pedido_id);
CREATE TABLE IF NOT EXISTS rastreo.seguimientos (
  id         bigserial PRIMARY KEY,
  pedido_id  uuid        NOT NULL,
  estado     text        NOT NULL,
  creado_en  timestamptz NOT NULL DEFAULT clock_timestamp()
);
-- Flota de laboratorio: Galápagos no tiene vehículos (provoca la compensación
-- «no hay vehículo disponible»).
INSERT INTO rastreo.vehiculos (id, zona, capacidad) VALUES
  ('UIO-001','QUITO',4000),('UIO-002','QUITO',4000),('UIO-003','QUITO',4000),
  ('GYE-001','GUAYAQUIL',4000),('GYE-002','GUAYAQUIL',4000),('GYE-003','GUAYAQUIL',4000),
  ('CUE-001','CUENCA',4000),('CUE-002','CUENCA',4000)
ON CONFLICT DO NOTHING;
RESET ROLE;

-- ---------------------------------------------------------------- facturacion
SET ROLE svc_facturacion;
SELECT public.logiandes_tablas_comunes('facturacion');
-- Sin UNIQUE(pedido_id) a propósito: la prueba debe demostrar que la
-- idempotencia la da el consumidor (mensajes_procesados), no una restricción.
-- En producción se añadiría además como defensa en profundidad.
CREATE SEQUENCE IF NOT EXISTS facturacion.numero_factura;
CREATE TABLE IF NOT EXISTS facturacion.facturas (
  id          bigserial PRIMARY KEY,
  numero      text          NOT NULL,
  pedido_id   uuid          NOT NULL,
  cliente     text          NOT NULL,
  total       numeric(12,2) NOT NULL,
  estado      text          NOT NULL CHECK (estado IN ('EMITIDA','ANULADA')),
  emitida_en  timestamptz   NOT NULL DEFAULT clock_timestamp(),
  anulada_en  timestamptz
);
CREATE INDEX IF NOT EXISTS facturas_pedido ON facturacion.facturas (pedido_id);
RESET ROLE;

-- ---------------------------------------------------------------- notificaciones
SET ROLE svc_notificaciones;
SELECT public.logiandes_tablas_comunes('notificaciones');
CREATE TABLE IF NOT EXISTS notificaciones.notificaciones (
  id         bigserial PRIMARY KEY,
  pedido_id  uuid        NOT NULL,
  plantilla  text        NOT NULL,
  canal      text        NOT NULL,
  enviada_en timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS notificaciones_pedido ON notificaciones.notificaciones (pedido_id);
RESET ROLE;

DROP FUNCTION public.logiandes_tablas_comunes(text);
