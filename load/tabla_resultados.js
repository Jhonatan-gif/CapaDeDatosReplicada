// Calcula la Tabla 1 de la Tarea 7 a partir de una carpeta de resultados (muestras cada 10 s,
// series de Prometheus, resumen de k6 y eventos de escalado).
// uso: node load/tabla_resultados.js <carpeta> [<carpeta> ...]   -> imprime JSON por perfil
// Definiciones (ver docs/resultados-tarea7.md):
//  - réplicas mín/máx: listas (readyReplicas) observadas durante la carga, por servicio.
//  - reacción HPA: desde que la carga ofrecida supera la capacidad de las réplicas mínimas
//    (2 Pods × 10 sol/s objetivo = 20 sol/s) hasta que la 3.ª réplica de pedidos está lista.
//  - reacción KEDA: desde que la cola de facturación/notificaciones supera 20 mensajes listos
//    hasta que hay una réplica más lista que antes (si estaba en 0: arranque en frío).
//  - oscilación: activaciones/desactivaciones de KEDA (0<->N) y cambios de sentido del HPA.
const fs = require('fs');
const path = require('path');
const fmt = (s) => (s == null ? null : Math.round(s));
for (const d of process.argv.slice(2)) {
  const t0 = +fs.readFileSync(path.join(d, 'inicio.epoch'));
  const fin = +fs.readFileSync(path.join(d, 'fin.epoch'));
  const k6 = JSON.parse(fs.readFileSync(path.join(d, 'k6-resumen.json')));
  const j = JSON.parse(fs.readFileSync(path.join(d, 'prometheus.json')));
  const filas = fs.readFileSync(path.join(d, 'muestras.tsv'), 'utf8').trim().split('\n').slice(1).map((l) => l.split('\t'));
  const col = { pedidos: 2, rastreo: 3, facturacion: 4, notificaciones: 5, orquestador: 6 };
  const listas = (f, s) => +(f[col[s]] || '0/0').split('/')[0];
  const enCarga = filas.filter((f) => +f[0] >= t0 && +f[0] <= fin);
  const replicas = {};
  for (const s of Object.keys(col)) {
    const v = enCarga.map((f) => listas(f, s)).filter((x) => !isNaN(x));
    replicas[s] = { min: Math.min(...v), max: Math.max(...v) };
  }
  // series de Prometheus (paso 10 s)
  const serie = (n, f = () => true) => (j.series[n] || []).filter((s) => f(s.etiquetas)).flatMap((s) => s.valores).filter((x) => x[1] != null);
  const sumaPorT = (pts) => { const m = new Map(); for (const [t, v] of pts) m.set(t, (m.get(t) || 0) + v); return [...m].sort((a, b) => a[0] - b[0]); };
  const carga = sumaPorT(serie('k6_solicitudes_por_s'));
  // Reacción del HPA: primer instante en que la carga ofrecida supera la capacidad de las réplicas
  // listas en ese momento (réplicas × objetivo de sol/s por Pod, OBJETIVO_RPS, 10 antes y 8 después
  // del ajuste) hasta que hay una réplica lista más.
  const objetivo = +(process.env.OBJETIVO_RPS || 10);
  const listasEn = (t) => { const f = filas.filter((x) => +x[0] <= t).slice(-1)[0]; return f ? listas(f, 'pedidos') : 0; };
  const desde = t0 + 60 * +(process.env.DESDE_MIN || 0);   // p. ej. 8 en el pico: reacción al salto
  const tSupera = (carga.find(([t, v]) => t >= desde && t <= fin && v > listasEn(t) * objetivo) || [])[0];
  const base = tSupera ? listasEn(tSupera) : 0;
  const tMas = (filas.find((f) => +f[0] >= (tSupera || Infinity) && listas(f, 'pedidos') > base) || [])[0];
  const reaccionHPA = tSupera && tMas ? { minuto: +((tSupera - t0) / 60).toFixed(1), desde_replicas: base, segundos: +tMas - tSupera } : null;
  const reaccionKEDA = {};
  for (const q of ['facturacion', 'notificaciones', 'rastreo']) {
    const cola = sumaPorT(serie('colas_listos', (e) => e.queue === `${q}.entrada`));
    const t1 = (cola.find(([t, v]) => t >= t0 && t <= fin && v > 20) || [])[0];
    if (!t1) { reaccionKEDA[q] = null; continue; }
    const antes = filas.filter((f) => +f[0] <= t1).slice(-1)[0];
    const base = antes ? listas(antes, q) : 0;
    const t2 = (filas.find((f) => +f[0] >= t1 && listas(f, q) > base) || [])[0];
    reaccionKEDA[q] = { desde_replicas: base, segundos: t2 ? +t2 - t1 : null };
  }
  // Oscilación medida en las muestras (réplicas DESEADAS, cada 10 s) desde el inicio de la carga
  // hasta el final de la observación: transiciones 0 -> N (activación) y N -> 0 (desactivación),
  // y cambios de sentido (subir después de bajar o al revés).
  const deseadas = (f, s) => +(f[col[s]] || '0/0').split('/')[1];
  const tras = filas.filter((f) => +f[0] >= t0);
  const oscil = {};
  for (const q of ['facturacion', 'notificaciones', 'rastreo', 'orquestador', 'pedidos']) {
    let act = 0, desact = 0, sentido = 0, cambios = 0;
    for (let i = 1; i < tras.length; i++) {
      const a = deseadas(tras[i - 1], q), b = deseadas(tras[i], q);
      if (a === 0 && b > 0) act++;
      if (a > 0 && b === 0) desact++;
      const sg = Math.sign(b - a);
      if (sg && sg !== sentido) { if (sentido) cambios++; sentido = sg; }
    }
    oscil[q] = { activaciones: act, desactivaciones: desact, cambios_de_sentido: cambios, max_deseadas: Math.max(...tras.map((f) => deseadas(f, q))) };
  }
  // cambios de sentido del HPA de pedidos (réplicas deseadas)
  const des = enCarga.map((f) => +(f[7] || '').split('[')[0]).filter((x) => !isNaN(x));
  let cambios = 0, dir = 0;
  for (let i = 1; i < des.length; i++) { const s = Math.sign(des[i] - des[i - 1]); if (s && s !== dir) { if (dir) cambios++; dir = s; } }
  const pend = Math.max(0, ...enCarga.map((f) => +f[8] || 0));
  const pgMax = Math.max(0, ...enCarga.map((f) => +f[9] || 0));
  const cpuNodo = serie('cpu_nodo_fraccion').filter(([t]) => t >= t0 && t <= fin).map(([, v]) => v * 8);
  console.log(JSON.stringify({
    carpeta: path.basename(d), duracion_min: +((fin - t0) / 60).toFixed(1),
    solicitudes: k6.solicitudes_api, tasa_media: +k6.tasa_media_por_s.toFixed(1),
    p50_ms: fmt(k6.p50_ms), p95_ms: fmt(k6.p95_ms), p99_ms: fmt(k6.p99_ms),
    tasa_error_pct: +(100 * k6.tasa_error).toFixed(3), errores: k6.errores, descartadas: k6.iteraciones_descartadas,
    replicas, reaccion_hpa_s: reaccionHPA, reaccion_keda: reaccionKEDA, oscilacion_keda: oscil,
    hpa_cambios_de_sentido: cambios, pods_pending_max: pend, conexiones_pg_max: pgMax,
    cpu_nodo_max_nucleos: +Math.max(...cpuNodo).toFixed(2),
  }));
}
