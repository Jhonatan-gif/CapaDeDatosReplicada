// SOSTENIDA (soak): 30 solicitudes/s (2 veces la carga media) durante 20 min, con subida y bajada de 2 min.
// En producción se repetiría 30-60 min o más para detectar fugas de memoria o de conexiones.
import { opcionesBase, submetricas, iteracion, resumen } from './comun.js';
export const options = { ...opcionesBase, thresholds: { ...opcionesBase.thresholds, ...submetricas },
  scenarios: { sostenida: { executor: 'ramping-arrival-rate', startRate: 5, timeUnit: '1s', preAllocatedVUs: 60, maxVUs: 400,
    stages: [{ target: 30, duration: '2m' }, { target: 30, duration: '20m' }, { target: 0, duration: '2m' }] } } };
export default iteracion;
export const handleSummary = resumen('sostenida');
