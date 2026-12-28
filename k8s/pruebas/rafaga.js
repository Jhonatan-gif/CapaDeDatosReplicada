// Ráfaga HTTP (HTTP flood) controlada contra el borde PROPIO: 200 solicitudes/s durante 30 s
// desde una sola IP, con un token válido (lo que se mide es la limitación por IP, no el JWT).
//   k6 run -e NODO=<ip> -e TOKEN=<jwt> -e PEDIDO=<uuid> rafaga.js   (SSL_CERT_FILE=/ca/ca.crt)
import http from 'k6/http';
import { Counter, Trend } from 'k6/metrics';

const porCodigo = { 200: new Counter('respuestas_200'), 429: new Counter('respuestas_429') };
const otros = new Counter('respuestas_otras');
const lat200 = new Trend('latencia_200', true);
const lat429 = new Trend('latencia_429', true);

export const options = {
  hosts: { 'api.logiandes.local:443': `${__ENV.NODO}:30443` },
  scenarios: {
    rafaga: { executor: 'constant-arrival-rate', rate: 200, timeUnit: '1s', duration: '30s',
              preAllocatedVUs: 100, maxVUs: 400 },
  },
  summaryTrendStats: ['avg', 'med', 'p(95)', 'p(99)', 'max'],
  discardResponseBodies: true,
};

export default function () {
  const r = http.get(`https://api.logiandes.local/api/pedidos/${__ENV.PEDIDO}`,
    { headers: { Authorization: `Bearer ${__ENV.TOKEN}` }, responseCallback: http.expectedStatuses(200, 429) });
  if (porCodigo[r.status]) porCodigo[r.status].add(1); else otros.add(1);
  if (r.status === 200) lat200.add(r.timings.duration);
  if (r.status === 429) lat429.add(r.timings.duration);
}

export function handleSummary(d) {
  const m = (n, s) => (d.metrics[n] ? d.metrics[n].values[s] : 0);
  const r = {
    solicitudes: m('http_reqs', 'count'), tasa_real_por_s: +m('http_reqs', 'rate').toFixed(1),
    respuestas_200: m('respuestas_200', 'count'), respuestas_429: m('respuestas_429', 'count'),
    respuestas_otras: m('respuestas_otras', 'count'), fallos_de_red: m('http_req_failed', 'passes'),
    p95_total_ms: +m('http_req_duration', 'p(95)').toFixed(1),
    p95_200_ms: +m('latencia_200', 'p(95)').toFixed(1), p95_429_ms: +m('latencia_429', 'p(95)').toFixed(1),
    max_ms: +m('http_req_duration', 'max').toFixed(1),
  };
  return { stdout: JSON.stringify(r, null, 1) + '\n' };
}
