# ADR 0003 · Modelo de despliegue · Enmienda de la Tarea 6

- **Estado:** Aceptada (segunda enmienda al ADR-0003 de la Tarea 1; la primera es `0003-modelo-de-despliegue-enmienda-t4.md`)
- **Fecha:** 2026-12-27
- **Origen:** ADR-0007 (malla), ADR-0007b (JWT), ADR-0007c (WAF)

## Lo que se mantiene

- AWS us-east-1 en 2 zonas de disponibilidad y us-east-2 para recuperación ante desastres.
- La capa de datos (PostgreSQL + Patroni, T3), la mensajería (RabbitMQ, T5) y el almacenamiento (MinIO/KES/Vault, T4) siguen en VM de las subredes privadas, fuera de Kubernetes.
- Presupuesto ≤ USD 700/mes.

## Lo que cambia

| Aspecto | Hasta la Tarea 5 | Desde la Tarea 6 |
|---|---|---|
| Cómputo de los servicios | Contenedores con Docker Compose en una VM de aplicación | **Kubernetes** con un Deployment y una ServiceAccount por servicio. Laboratorio: kind 1 nodo (v1.37). Producción: **k3s en las VM de aplicación de la T2** (3 nodos en 2 AZ). Se descarta EKS: su plano de control (~USD 73/mes) no cabe junto a RabbitMQ y Vault |
| Comunicación interna | TLS solo hacia RabbitMQ y PostgreSQL | **Istio**: mTLS estricto y autorización por identidad (ADR-0007) |
| Entrada pública | API de pedidos expuesta sin autenticación | **Un único borde**: Nginx + ModSecurity + CRS (ADR-0007c) detrás de un NLB de AWS, solo en 443 |
| Identidad | Ninguna | **Keycloak 26.4** en el clúster, con base y rol propios en el PostgreSQL de la T3 |
| Grupos de seguridad | Subred de aplicación accesible desde la de administración | Solo el NLB llega al NodePort del borde. Los nodos k3s salen solo hacia 10.0.13.0/24:5671 (RabbitMQ) y 10.0.11.10:5432 (HAProxy), lo mismo que declaran los `ServiceEntry` |
| Costo adicional estimado | — | NLB (~USD 18/mes); Keycloak e istiod dentro de los nodos existentes. Sigue dentro de USD 700/mes |
