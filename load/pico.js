// PICO (spike): base de 15/s, salto brusco a 60/s (4 veces) en 30 s, 2,5 min arriba, vuelta a 15/s.
// 0-3 min: 5 -> 15/s · 3-8 min: 15/s · 8-8,5 min: 15 -> 60/s · 8,5-11 min: 60/s · 11-11,5 min: 60 -> 15/s · 11,5-20 min: 15/s
import { opcionesBase, submetricas, iteracion, resumen } from './comun.js';
export const options = { ...opcionesBase, thresholds: { ...opcionesBase.thresholds, ...submetricas },
  scenarios: { pico: { executor: 'ramping-arrival-rate', startRate: 5, timeUnit: '1s', preAllocatedVUs: 80, maxVUs: 500,
    stages: [{ target: 15, duration: '3m' }, { target: 15, duration: '5m' }, { target: 60, duration: '30s' },
             { target: 60, duration: '2m30s' }, { target: 15, duration: '30s' }, { target: 15, duration: '8m30s' }] } } };
export default iteracion;
export const handleSummary = resumen(__ENV.PERFIL || 'pico');
