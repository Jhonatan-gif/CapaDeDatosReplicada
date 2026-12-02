# Cliente de la subred de aplicación: generador de carga y scripts de medición
FROM python:3.12-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends postgresql-client \
 && rm -rf /var/lib/apt/lists/*
RUN pip install --no-cache-dir "psycopg[binary]>=3.2,<3.3" "matplotlib>=3.9,<3.10"
