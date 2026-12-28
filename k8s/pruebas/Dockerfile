# Cliente de pruebas de seguridad de la Tarea 6 (solo contra el laboratorio propio).
FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends curl jq ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /pruebas
COPY cliente_oidc.py trafico_legitimo.py resumen_waf.py auditoria_waf.py cliente_legitimo.py rafaga.js ./
ENV PYTHONUNBUFFERED=1
