// Prueba de humo extremo a extremo (make test): token OIDC -> POST pedido por el borde (WAF + JWT + mTLS)
// -> SAGA (orquestador, rastreo, facturación, notificaciones por RabbitMQ) -> pedido CONFIRMADO -> factura.
import http from 'k6/http';
import { sleep } from 'k6';
import { opcionesBase, obtenerToken, pedidoAleatorio, API } from './comun.js';
export const options = { ...opcionesBase, thresholds: {}, scenarios: { humo: { executor: 'shared-iterations', iterations: 1, vus: 1, maxDuration: '3m' } } };
export default function () {
  const cab = { Authorization: `Bearer ${obtenerToken()}`, 'Content-Type': 'application/json' };
  const t0 = Date.now();
  const p = pedidoAleatorio(); p.cliente = p.cliente.replace('MOROSO-', ''); p.zona = 'QUITO'; p.observaciones = 'prueba de humo';
  const r = http.post(API, JSON.stringify(p), { headers: cab });
  console.log(`HUMO POST ${r.status} ${r.body}`);
  if (r.status !== 201) { console.log('HUMO RESULTADO FALLA'); return; }
  const id = r.json('pedido_id'); let estado = '';
  for (let i = 0; i < 60 && !['CONFIRMADO', 'CANCELADO'].includes(estado); i++) { sleep(1); estado = http.get(`${API}/${id}`, { headers: cab }).json('estado'); }
  console.log(`HUMO pedido ${id} estado ${estado} en ${Date.now() - t0} ms`);
  const f = http.get(`${API}/${id}/factura`, { headers: cab });
  console.log(`HUMO factura ${f.status} ${f.body}`);
  console.log(`HUMO RESULTADO ${estado === 'CONFIRMADO' && f.status === 200 ? 'OK' : 'FALLA'} pedido_id=${id}`);
}
