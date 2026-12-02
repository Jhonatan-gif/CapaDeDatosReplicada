-- Esquema mínimo de la Tarea 3 (se ejecuta como superusuario en la BD logiandes)
SET ROLE app_logiandes;

-- Tabla del experimento de conmutación por error (Guía 3)
CREATE TABLE IF NOT EXISTS prueba_failover (
  id      bigint PRIMARY KEY,
  creado  timestamptz NOT NULL DEFAULT now()
);

-- Tabla de negocio usada en el experimento PITR (borrado accidental)
CREATE TABLE IF NOT EXISTS pedidos (
  id        bigserial PRIMARY KEY,
  cliente   text        NOT NULL,
  estado    text        NOT NULL CHECK (estado IN ('pendiente','enviado','entregado','cancelado')),
  total     numeric(12,2) NOT NULL,
  creado    timestamptz NOT NULL DEFAULT now()
);

RESET ROLE;
