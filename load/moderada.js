// Carga MODERADA para dimensionar requests (Paso 1): 15 solicitudes/s (la carga media del
// laboratorio) durante 6 min, con réplicas fijas y sin autoescalado.
import { opcionesBase, submetricas, iteracion, resumen } from './comun.js';
export const options = { ...opcionesBase, thresholds: { ...opcionesBase.thresholds, ...submetricas },
  scenarios: { moderada: { executor: 'ramping-arrival-rate', startRate: 5, timeUnit: '1s', preAllocatedVUs: 30, maxVUs: 200,
    stages: [{ target: 15, duration: '1m' }, { target: 15, duration: '5m' }] } } };
export default iteracion;
export const handleSummary = resumen('moderada');
