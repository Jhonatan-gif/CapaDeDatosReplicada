# Corridas descartadas (Tarea 7)

Se conservan como evidencia de los hallazgos; no entran en la Tabla 1.

| Corrida | Motivo |
|---|---|
| `rampa-20261228-005205` | El equipo anfitrión se quedó sin memoria (Windows con 74 MB disponibles, ~19 000 páginas/s; `.wslconfig` reservaba 12 GB a Docker en un equipo de 15,5 GB). El plano de control de Kubernetes entró en bucle de reinicios y el 99,5 % de las solicitudes agotó el tiempo desde el primer segundo. Se bajó la memoria de WSL a 9 GB y se repitió. |
| `rampa-20261228-105050` | Válida hasta el minuto 12,8. Ahí se agotó la flota de vehículos de la simulación (32 000 cupos, nunca liberados) y desde entonces las SAGA se cancelaban por `SIN_VEHICULO`. Además aún tenía la sonda de disponibilidad que marcaba «no listo» un Pod con el pool ocupado (corregida en la imagen 1.3). Útil para el hallazgo de la sonda y de la oscilación de KEDA. |
| `pico-20261228-111938` | Toda la corrida con la flota agotada: facturación no recibió ningún mensaje. Muestra el cuello de botella del orquestador (cola de 5 807) y la pérdida de liderazgo del kube-controller-manager (`control-plane-liderazgo.txt`). |
| `sostenida-20261228-114812` | Toda la corrida con la flota agotada. |

Corrección: `load/nueva-jornada.sh`, que `ejecutar.sh` llama antes de cada perfil.
| `pico-control-*` | Control con la configuración inicial para separar el efecto del ajuste de la deriva del entorno. Interrumpida en el minuto 9 por falta de tiempo antes de la entrega: queda como trabajo pendiente. |
