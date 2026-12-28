# Imagen única de los servicios de LogiAndes (Tareas 5, 6 y 7); el servicio se elige
# con la variable SERVICIO y el comando python -m <servicio>.app
FROM python:3.12-slim
RUN useradd --system --uid 10001 servicio
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY comun ./comun
COPY pedidos ./pedidos
COPY orquestador ./orquestador
COPY rastreo ./rastreo
COPY facturacion ./facturacion
COPY notificaciones ./notificaciones
COPY carga ./carga
USER servicio
ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1
