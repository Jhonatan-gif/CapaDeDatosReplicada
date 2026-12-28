# load/ · Pruebas de carga con k6 (Tarea 7)

Perfiles contra la API **a través del borde de la Tarea 6** (TLS, WAF, límite por IP, JWT). Cada
iteración es un `POST /api/pedidos` (85 %, genera la SAGA y mensajes para rastreo, facturación y
notificaciones) o un `GET /api/pedidos/<id>` (15 %). El token se obtiene con credenciales de cliente
(`integracion-farmasur`); el secreto se monta como archivo, nunca va en la línea de órdenes.

| Perfil | Archivo | Forma (solicitudes/s) | SLO evaluados |
|---|---|---|---|
| moderada | `moderada.js` | 5 → 15 en 1 min, 15 durante 5 min (dimensionamiento, réplicas fijas) | p95 < 400 ms, error < 0,1 % |
| rampa | `rampa.js` | 5 → 15 (2 min) → 45 = 3× la media (10 min), 45 (4 min), → 0 (4 min) | ídem |
| pico | `pico.js` | 15 (8 min), salto a 60 en 30 s, 60 durante 2,5 min, 15 hasta el min 20 | ídem |
| sostenida | `sostenida.js` | → 30 (2 min), 30 durante 20 min, → 0 (2 min) | ídem |
| frío | `frio.js` | 5 pedidos y sondeo de estado (escalado desde cero) | — |

Carga media del laboratorio = 15 sol/s (la que el nodo único sostiene con holgura, medida en la carga moderada).

## Ejecución

```bash
bash load/ejecutar.sh <perfil> [etiqueta] [segundos_de_observación_final]
```

- k6 corre en un contenedor con IP fija **172.19.0.250** en la red `kind`. El borde exime **solo esa
  IP** del límite de 20 sol/s por IP (`geo` en `k8s/borde/nginx-borde.conf.template`); WAF, TLS y JWT
  siguen aplicando. Sin la exención, toda la carga saldría de una IP y el borde respondería 429.
- Métricas de k6 a Prometheus por *remote write* (etiqueta `perfil`).
- `muestreo.sh`: muestra propia cada 10 s (réplicas listas/deseadas, HPA, Pods Pending, conexiones a PostgreSQL).
- Al final: eventos de escalado (`eventos.txt`) y exportación de Prometheus con paso de 10 s
  (`exportar_prometheus.py` → `prometheus.json`).
- `tabla_resultados.js` calcula la Tabla 1 (réplicas, reacción, oscilación); `analizar_consumo.js`,
  el consumo por servicio usado en el dimensionamiento.

Los resultados quedan en `load/resultados/<perfil>-<fecha>/` (`invalidas/` guarda la corrida de rampa
que coincidió con el agotamiento de memoria del equipo anfitrión; ver `docs/resultados-tarea7.md`).
