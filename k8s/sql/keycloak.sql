-- Base y rol propios de Keycloak en el clúster PostgreSQL de la Tarea 3.
-- La contraseña llega por la variable de psql :pw (stdin), nunca en el repositorio.
SET client_min_messages = warning;
SELECT format('CREATE ROLE keycloak LOGIN PASSWORD %L CONNECTION LIMIT 30', :'pw')
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'keycloak') \gexec
ALTER ROLE keycloak PASSWORD :'pw';
SELECT 'CREATE DATABASE keycloak OWNER keycloak'
 WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'keycloak') \gexec
REVOKE ALL ON DATABASE keycloak FROM PUBLIC;
GRANT CONNECT ON DATABASE keycloak TO keycloak;
