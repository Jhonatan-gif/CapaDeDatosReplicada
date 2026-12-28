// RAMPA: crecimiento gradual hasta 3 veces la carga media (15 -> 45 solicitudes/s), meseta y bajada.
// 0-2 min: 5 -> 15/s · 2-12 min: 15 -> 45/s · 12-16 min: 45/s · 16-20 min: 45 -> 0/s
import { opcionesBase, submetricas, iteracion, resumen } from './comun.js';
export const options = { ...opcionesBase, thresholds: { ...opcionesBase.thresholds, ...submetricas },
  scenarios: { rampa: { executor: 'ramping-arrival-rate', startRate: 5, timeUnit: '1s', preAllocatedVUs: 60, maxVUs: 400,
    stages: [{ target: 15, duration: '2m' }, { target: 45, duration: '10m' }, { target: 45, duration: '4m' },
             { target: 0, duration: '4m' }] } } };
export default iteracion;
export const handleSummary = resumen('rampa');
