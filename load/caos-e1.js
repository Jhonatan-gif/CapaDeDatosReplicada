// Carga MODERADA para los experimentos de resiliencia del Proyecto Final (chaos/experimentos.sh):
// 10 pedidos/s durante 4 min (repetición de E1). Registra el pedido_id de cada 201 (escritura confirmada al cliente)
// para comparar después con la base de datos (método de la Tarea 3: escrituras confirmadas perdidas).
import http from 'k6/http';
import { check } from 'k6';
import { opcionesBase, resumen, obtenerToken, pedidoAleatorio, API } from './comun.js';
export const options = { ...opcionesBase, thresholds: {},
  scenarios: { caos: { executor: 'constant-arrival-rate', rate: 10, timeUnit: '1s', duration: '4m', preAllocatedVUs: 30, maxVUs: 150 } } };
export default function () {
  const cab = { Authorization: `Bearer ${obtenerToken()}`, 'Content-Type': 'application/json' };
  const r = http.post(API, JSON.stringify(pedidoAleatorio()), { headers: cab, tags: { name: 'POST /api/pedidos', api: 'si' }, timeout: '15s' });
  if (check(r, { 'pedido 201': (x) => x.status === 201 })) console.log(`OK201 ${r.json('pedido_id')}`);
}
export const handleSummary = resumen('caos-e1');
