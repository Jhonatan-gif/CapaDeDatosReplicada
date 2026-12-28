// Resume CPU (milinúcleos) y memoria (MiB) por servicio y contenedor en la ventana estable de una prueba.
// uso: node load/analizar_consumo.js <prometheus.json> <desde_s_tras_inicio> <hasta_s_tras_inicio>
const fs = require('fs');
const [archivo, desde, hasta] = process.argv.slice(2);
const j = JSON.parse(fs.readFileSync(archivo));
const ini = j.inicio + 120 + +desde, fin = j.inicio + 120 + +hasta; // el export empieza 120 s antes
const app = (pod) => (pod || '').replace(/-[a-z0-9]+-[a-z0-9]+$/, '');
const est = (v) => { v = v.sort((a, b) => a - b); const p = (q) => v[Math.min(v.length - 1, Math.floor(q * v.length))];
  return { n: v.length, media: v.reduce((a, b) => a + b, 0) / v.length, p95: p(0.95), max: v[v.length - 1] }; };
const tabla = {};
for (const [serie, factor, col] of [['cpu_app_por_pod', 1000, 'cpu_app_m'], ['cpu_proxy_por_pod', 1000, 'cpu_proxy_m'], ['mem_app_por_pod', 1 / 1048576, 'mem_app_MiB']]) {
  const porApp = {};
  for (const s of j.series[serie]) {
    const a = app(s.etiquetas.pod); if (!/^(pedidos|rastreo|facturacion|notificaciones|orquestador)$/.test(a)) continue;
    for (const [t, v] of s.valores) if (t >= ini && t <= fin && v != null && v > 0) (porApp[a] ||= []).push(v * factor);
  }
  for (const [a, v] of Object.entries(porApp)) (tabla[a] ||= {})[col] = est(v);
}
const f = (x) => x ? `${x.media.toFixed(0)} / ${x.p95.toFixed(0)} / ${x.max.toFixed(0)}` : '-';
console.log('servicio\tCPU app m (media/p95/máx por Pod)\tCPU proxy m\tMemoria app MiB');
for (const [a, c] of Object.entries(tabla).sort()) console.log(`${a}\t${f(c.cpu_app_m)}\t${f(c.cpu_proxy_m)}\t${f(c.mem_app_MiB)}`);
