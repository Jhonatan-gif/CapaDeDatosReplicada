// Funciones comunes de los perfiles de carga de la Tarea 7 (k6 v2).
// Cada iteración es una solicitud a la API A TRAVÉS DEL BORDE de la Tarea 6 (TLS, WAF, JWT):
//   85 % POST /api/pedidos (genera PedidoCreado -> SAGA -> mensajes a rastreo, facturación y
//   notificaciones) y 15 % GET /api/pedidos/<id> de un pedido creado por el mismo VU.
// El token se obtiene con credenciales de cliente (integracion-farmasur) y se renueva 60 s antes
// de caducar. El secreto se lee de un archivo montado, no de la línea de órdenes.
import http from 'k6/http';
import { check } from 'k6';

const SECRETO = open('/secretos/cliente_farmasur').trim();
const NODO = __ENV.NODO || '172.19.0.7';
const KC = 'https://auth.logiandes.local/realms/logiandes/protocol/openid-connect/token';
export const API = 'https://api.logiandes.local/api/pedidos';

// SLO heredados de la Tarea 1: p95 de escritura < 400 ms; errores < 0,1 %
export const umbrales = {
  'http_req_duration{api:si}': ['p(95)<400'],
  'http_req_failed{api:si}': ['rate<0.001'],
};
export const opcionesBase = {
  hosts: { 'api.logiandes.local:443': `${NODO}:30443`, 'auth.logiandes.local:443': `${NODO}:30443` },
  summaryTrendStats: ['avg', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
  discardResponseBodies: false,
  thresholds: umbrales,
};

const CLIENTES = ['FARMASUR-UIO', 'FARMASUR-GYE', 'BOTICAS-ANDINAS', 'DISTRIBUIDORA-AUSTRO', 'MEDICITY-CUE',
  'FARMAPLUS-SCZ', 'SALUD-INSULAR', 'LAB-PACIFICO', 'HOSPITAL-NORTE', 'CLINICA-SUR'];
const ZONAS = ['QUITO', 'QUITO', 'GUAYAQUIL', 'GUAYAQUIL', 'CUENCA', 'GALAPAGOS'];
const DIRECCIONES = ['Av. Amazonas N34-120 y Av. República, oficina #204', 'Calle Sucre 1-45 (junto a \'La Esquina\')',
  'Km 4,5 vía a Daule, bodega 7', 'Av. Solano y Remigio Crespo, local 3', 'Puerto Ayora, Av. Charles Darwin s/n'];
const OBSERVACIONES = ['Mantener cadena de frío: < 8 °C y > 2 °C', 'Frágil -- no apilar', 'Entregar de 08:00 a 12:00',
  '24 unidades; select de muestras para control de calidad', null, null, null];
const elegir = (a) => a[Math.floor(Math.random() * a.length)];

let token = null;
let tokenHasta = 0;
const misPedidos = [];

export function obtenerToken() {
  if (token && Date.now() < tokenHasta) return token;
  const r = http.post(KC, { grant_type: 'client_credentials', client_id: 'integracion-farmasur', client_secret: SECRETO },
    { tags: { name: 'token', api: 'no' }, timeout: '10s' });
  if (r.status === 200) {
    const j = r.json();
    token = j.access_token;
    tokenHasta = Date.now() + (j.expires_in - 60) * 1000;
  } else {
    console.log(`TOKEN fallo ${r.status} ${String(r.body).slice(0, 120)}`); token = null;
  }
  return token;
}

export function pedidoAleatorio() {
  // 2 % de clientes morosos: facturación rechaza y la SAGA compensa (libera el vehículo)
  const cliente = Math.random() < 0.02 ? 'MOROSO-' + elegir(CLIENTES) : elegir(CLIENTES);
  const p = { cliente, zona: elegir(ZONAS), total: Math.round((20 + Math.random() * 1980) * 100) / 100,
    direccion: elegir(DIRECCIONES) };
  const o = elegir(OBSERVACIONES);
  if (o) p.observaciones = o;
  return p;
}

export function iteracion() {
  const t = obtenerToken();
  const cab = { Authorization: `Bearer ${t}`, 'Content-Type': 'application/json' };
  if (misPedidos.length > 0 && Math.random() < 0.15) {
    const id = misPedidos[Math.floor(Math.random() * misPedidos.length)];
    const r = http.get(`${API}/${id}`, { headers: cab, tags: { name: 'GET /api/pedidos/{id}', api: 'si' }, timeout: '15s' });
    check(r, { 'consulta 200': (x) => x.status === 200 });
    return;
  }
  const r = http.post(API, JSON.stringify(pedidoAleatorio()), { headers: cab,
    tags: { name: 'POST /api/pedidos', api: 'si' }, timeout: '15s' });
  if (check(r, { 'pedido 201': (x) => x.status === 201 })) {
    misPedidos.push(r.json('pedido_id'));
    if (misPedidos.length > 20) misPedidos.shift();
  }
}

export function resumen(perfil) {
  return (d) => {
    const v = (m, s) => (d.metrics[m] && d.metrics[m].values[s] !== undefined ? d.metrics[m].values[s] : null);
    const r = {
      perfil,
      solicitudes_api: v('http_reqs{api:si}', 'count'),
      tasa_media_por_s: v('http_reqs{api:si}', 'rate'),
      p50_ms: v('http_req_duration{api:si}', 'med'), p95_ms: v('http_req_duration{api:si}', 'p(95)'),
      p99_ms: v('http_req_duration{api:si}', 'p(99)'), max_ms: v('http_req_duration{api:si}', 'max'),
      tasa_error: v('http_req_failed{api:si}', 'rate'),
      errores: v('http_req_failed{api:si}', 'passes'),
      tokens_pedidos: v('http_reqs{name:token}', 'count'),
      vus_max: v('vus_max', 'max'),
      iteraciones_descartadas: v('dropped_iterations', 'count'),
      umbrales: Object.fromEntries(Object.entries(d.metrics).filter(([, m]) => m.thresholds)
        .map(([k, m]) => [k, Object.fromEntries(Object.entries(m.thresholds).map(([t, x]) => [t, x.ok]))])),
    };
    return { '/resultados/k6-resumen.json': JSON.stringify(r, null, 1), stdout: JSON.stringify(r, null, 1) + '\n' };
  };
}

// Submétricas por etiqueta para que aparezcan en el resumen
export const submetricas = {
  'http_reqs{api:si}': [], 'http_reqs{name:token}': [],
  'http_req_duration{name:POST /api/pedidos}': [], 'http_req_duration{name:GET /api/pedidos/{id}}': [],
};
