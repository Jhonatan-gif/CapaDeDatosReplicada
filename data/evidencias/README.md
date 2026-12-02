# Evidencias de la Tarea 3

Las generan los scripts de `data/scripts/` (no se editan a mano):

| Carpeta / archivo | Script | Contenido |
|---|---|---|
| `00-inicial/` | `inicializar.sh` | `patronictl list`, `pgbackrest info`, respaldo completo, configuración efectiva, `pg_hba_file_rules` |
| `01-acceso/` | `verificar-acceso.sh` | Pruebas de TLS, SCRAM, rw/ro y aislamiento de red |
| `estado-*/` | `estado.sh` | Estado del clúster, de la replicación y del archivado |
| `failover-async-*/`, `failover-sync-*/` | `experimento-failover.sh` | `carga.csv`, `eventos.json`, `resultados.json`, `resumen.md`, `figura_failover.png`, logs de reincorporación |
| `pitr-*/` | `experimento-pitr.sh` | Log de `pgbackrest restore`, consultas de control, `resultados.json` |
| `tabla1.md` | `scripts/carga/tabla_comparacion.py` | Tabla 1: objetivos frente a valores medidos |

Revisa que ningún archivo contenga secretos antes de hacer commit (los scripts no imprimen contraseñas).
