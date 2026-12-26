-- Tarea 5 · Un rol de base de datos y un esquema por servicio (base logiandes).
-- Se ejecuta como superusuario con psql; las contraseñas llegan como variables
-- (-v pw_pedidos=...) desde services/.secretos/ y nunca se escriben en el repositorio.
-- Ningún servicio puede leer ni escribir el esquema de otro (base de datos por
-- servicio a nivel lógico, sobre el clúster Patroni de la Tarea 3).
\set ON_ERROR_STOP on
SET client_min_messages = warning;

DO $$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'servicios') THEN
    CREATE ROLE servicios NOLOGIN;
  END IF;
END $$;

SELECT format('CREATE ROLE %I LOGIN IN ROLE servicios', r)
FROM unnest(ARRAY['svc_pedidos','svc_orquestador','svc_rastreo','svc_facturacion','svc_notificaciones']) r
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = r) \gexec

GRANT CONNECT ON DATABASE logiandes TO servicios;

ALTER ROLE svc_pedidos        PASSWORD :'pw_pedidos';
ALTER ROLE svc_orquestador    PASSWORD :'pw_orquestador';
ALTER ROLE svc_rastreo        PASSWORD :'pw_rastreo';
ALTER ROLE svc_facturacion    PASSWORD :'pw_facturacion';
ALTER ROLE svc_notificaciones PASSWORD :'pw_notificaciones';

CREATE SCHEMA IF NOT EXISTS pedidos        AUTHORIZATION svc_pedidos;
CREATE SCHEMA IF NOT EXISTS orquestador    AUTHORIZATION svc_orquestador;
CREATE SCHEMA IF NOT EXISTS rastreo        AUTHORIZATION svc_rastreo;
CREATE SCHEMA IF NOT EXISTS facturacion    AUTHORIZATION svc_facturacion;
CREATE SCHEMA IF NOT EXISTS notificaciones AUTHORIZATION svc_notificaciones;

ALTER ROLE svc_pedidos        SET search_path = pedidos;
ALTER ROLE svc_orquestador    SET search_path = orquestador;
ALTER ROLE svc_rastreo        SET search_path = rastreo;
ALTER ROLE svc_facturacion    SET search_path = facturacion;
ALTER ROLE svc_notificaciones SET search_path = notificaciones;

-- Límite de conexiones por servicio (protege max_connections = 100 del clúster)
ALTER ROLE svc_pedidos        CONNECTION LIMIT 12;
ALTER ROLE svc_orquestador    CONNECTION LIMIT 20;
ALTER ROLE svc_rastreo        CONNECTION LIMIT 12;
ALTER ROLE svc_facturacion    CONNECTION LIMIT 12;
ALTER ROLE svc_notificaciones CONNECTION LIMIT 12;
