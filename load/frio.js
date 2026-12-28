// Prueba de ESCALADO DESDE CERO (Tarea 7, Paso 3): con facturación y notificaciones en 0 réplicas,
// crea 5 pedidos y consulta cada segundo su estado y la factura del primero, registrando la hora
// (ms) de cada cambio. Se ejecuta junto con scaling/pruebas/escalado-desde-cero.sh.
import http from 'k6/http';
import { sleep } from 'k6';
import { opcionesBase } from './comun.js';
export const options = { hosts: opcionesBase.hosts, vus: 1, iterations: 1, thresholds: {} };
const SECRETO = open('/secretos/cliente_farmasur').trim();
const KC = 'https://auth.logiandes.local/realms/logiandes/protocol/openid-connect/token';
const API = 'https://api.logiandes.local/api/pedidos';
export default function () {
  const tok = http.post(KC, { grant_type: 'client_credentials', client_id: 'integracion-farmasur', client_secret: SECRETO }).json('access_token');
  const cab = { headers: { Authorization: `Bearer ${tok}`, 'Content-Type': 'application/json' } };
  const t0 = Date.now(); const ids = []; const linea = [];
  for (let i = 0; i < 5; i++) {
    const r = http.post(API, JSON.stringify({ cliente: 'FARMASUR-UIO', zona: 'QUITO', total: 100 + i, direccion: 'Av. Amazonas N34-120' }), cab);
    ids.push(r.json('pedido_id')); linea.push({ t_ms: Date.now() - t0, evento: `POST pedido ${i + 1}`, codigo: r.status });
  }
  const estados = {}; let factura = null;
  while (Date.now() - t0 < 180000) {
    for (const id of ids) {
      const e = http.get(`${API}/${id}`, cab).json('estado');
      if (e !== estados[id]) { estados[id] = e; linea.push({ t_ms: Date.now() - t0, evento: `pedido ${id.slice(0, 8)} -> ${e}` }); }
    }
    const f = http.get(`${API}/${ids[0]}/factura`, cab).status;
    if (f !== factura) { factura = f; linea.push({ t_ms: Date.now() - t0, evento: `GET factura del pedido 1 -> HTTP ${f}` }); }
    if (ids.every((id) => estados[id] === 'CONFIRMADO' || estados[id] === 'CANCELADO') && f === 200) break;
    sleep(1);
  }
  console.log('LINEA ' + JSON.stringify({ inicio_epoch_ms: t0, linea }));
}
