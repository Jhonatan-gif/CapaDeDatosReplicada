-- Tarea 6: datos de entrega que escribe el usuario (dirección y observaciones).
-- Son texto libre: el caso típico de falsos positivos del OWASP CRS en el borde.
ALTER TABLE pedidos.pedidos ADD COLUMN IF NOT EXISTS direccion     text;
ALTER TABLE pedidos.pedidos ADD COLUMN IF NOT EXISTS observaciones text;
ALTER TABLE pedidos.pedidos ADD COLUMN IF NOT EXISTS creado_por    text;
