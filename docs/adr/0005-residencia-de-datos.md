# ADR 0005 · Residencia de los documentos, evidencias y respaldos, y custodia de sus claves

- **Estado:** Aceptado
- **Fecha:** 2026-12-26
- **Relacionado con:** Tarea 1 (ADR-0003, modelo de despliegue: AWS us-east-1 en 2 AZ y us-east-2 para recuperación; comprobantes 7 años con Object Lock; latencia Quito ≈ 100 ms; presupuesto ≤ USD 700/mes; riesgos R-08 LOPDP y R-09 secretos), ADR-0004 (respaldos de la capa de datos), ADR-0006 (plataforma de almacenamiento)
- **Modifica:** ADR-0003 en la **custodia de las claves** del almacenamiento de objetos (ver [enmienda](0003-modelo-de-despliegue-enmienda-t4.md))
- **Evidencias:** `storage/evidencias/` (pruebas del 2026-12-26)

## Contexto

El almacenamiento de objetos de LogiAndes guarda tres clases de datos, todos con datos personales. La Ley Orgánica de Protección de Datos Personales (LOPDP) del Ecuador no prohíbe guardarlos fuera del país, pero exige para la **transferencia internacional** un país con nivel adecuado de protección o **garantías adecuadas** (cláusulas contractuales, DPA con el encargado), además de medidas de seguridad proporcionales y la capacidad de atender los derechos de los titulares (acceso, rectificación, eliminación). El ADR-0003 ya ubicó la plataforma en AWS us-east-1 con DPA, y cifrado con AWS KMS.

Lo que la Tarea 4 añade al análisis:

1. **La custodia de la clave decide quién puede leer los datos.** Con AWS KMS, el proveedor gestiona la clave raíz. Con Vault + KES (implementado en esta tarea), la clave raíz se sella con 5 fragmentos Shamir (umbral 3) en manos de custodios de LogiAndes. Sin ellos, ni el proveedor ni un atacante con los discos leen nada: se probó que con Vault sellado MinIO no puede ni cifrar ni descifrar (`paso3-desellado`).
2. **Perder la clave equivale a borrar los datos.** Retirar una clave aún en uso dejó ilegible una versión de documento; solo se recuperó restaurando la instantánea de Vault (`paso3-cifrado-rotacion`, pasos D y E). Las instantáneas de Vault y los fragmentos son, por lo tanto, tan críticos como los propios datos, y necesitan copia fuera del sitio.
3. **Retenciones distintas por dato** (tributaria, operativa, técnica), que condicionan Object Lock y la rotación de claves.

### Inventario de datos (Tabla 1 del enunciado, completa)

| Dato | Bucket | Clave KMS | Contiene datos personales | Retención | Ubicación propuesta |
|---|---|---|---|---|---|
| Guías y facturas (RIDE/XML) | `documentos` | `clave-documentos` → rotada a `clave-documentos-2` | Sí (nombres, RUC/cédula, direcciones) | **7 años** (normativa tributaria; Object Lock *compliance* en producción, ADR-0003). Versiones anteriores: 90 días | **us-east-1** (primaria) + réplica en **us-east-2** |
| Fotos y firmas de entrega | `evidencias` | `clave-evidencias` | Sí (imagen y firma del receptor, nombre, posible ubicación en EXIF) | **2 años** (plazo de reclamos; regla ILM de 730 días). Versiones anteriores: 30 días | **us-east-1** + réplica en **us-east-2** |
| Respaldos de PostgreSQL | `pg-backups` | `clave-respaldos` + cifrado del repositorio pgBackRest (AES-256-CBC) | Sí (pedidos y clientes) | **2 completos + 7 diferenciales + WAL** (≈ 2 semanas). Lo expirado queda 7 días como versión no actual | **us-east-1** (repo2) + **repo3 en us-east-2** con cuenta y clave de cifrado propias |
| Claves KMS (envueltas) y estado de Vault | Vault (KV `kv/logiandes`, Transit `kes-envoltura`) | Clave raíz de Vault (sellado Shamir 3 de 5) | No (material criptográfico) | Mientras exista un objeto o versión cifrado con ellas | Vault en **us-east-1**. Instantáneas Raft cifradas en **us-east-2** y **en Ecuador** (fuera de línea) |
| Fragmentos de desellado | — (fuera de cualquier sistema) | — | No | Permanente; se regeneran con `vault operator rekey` | **Ecuador**: 5 custodios (sobres sellados o PGP), nunca 3 en el mismo lugar |

Volúmenes que justifican las cuotas (supuestos de la Tarea 1: 2 500 pedidos/día):

| Bucket | Supuesto por pedido | Crecimiento | Cuota configurada |
|---|---|---|---|
| `documentos` | guía PDF ≈ 100 KB + factura (XML + RIDE) ≈ 100 KB | ≈ 0,5 GB/día ≈ 180 GB/año | 250 GiB (año 1 + margen; se revisa cada año, porque con 7 años de retención crece hasta ≈ 1,3 TB) |
| `evidencias` | 2 fotos ≈ 250 KB c/u + firma ≈ 10 KB | ≈ 1,3 GB/día ≈ 465 GB/año | 600 GiB (1 año + versiones; se estabiliza a los 2 años por la regla ILM) |
| `pg-backups` | BD transaccional < 20 GB a 3 años; compresión zstd medida 7,6 : 1 | 2 completos + 7 diferenciales + 14 días de WAL ≈ 60 GB | 100 GiB |

La cuota de MinIO no es instantánea: se aplica contra el uso que calcula el escáner en segundo plano (en las pruebas empezó a rechazar a los 32 y 47 s, con 1,2 y 2,3 MiB guardados para un límite de 1 MiB). Por eso se dimensiona con margen y se alerta al 80 %.

## Alternativas consideradas

| Criterio | A. Todo en Ecuador (centro de datos local + segunda ciudad) | B. AWS us-east-1/us-east-2 con AWS KMS (ADR-0003 original) | **C. Mixto: datos en AWS, claves bajo custodia de LogiAndes (elegida)** |
|---|---|---|---|
| LOPDP | Sin transferencia internacional; lo más simple de justificar | Transferencia internacional con DPA y cláusulas; el proveedor también controla la clave | Transferencia con DPA y cláusulas, **más** clave inaccesible para el proveedor: refuerza las garantías adecuadas y la minimización del acceso |
| Latencia (desde Quito) | ≈ 5-20 ms | ≈ 100 ms (Tarea 1) | ≈ 100 ms. Los documentos se suben de forma asíncrona tras la entrega, así que no afecta al SLO-1. KES usa caché de claves (5 min), así que Vault no agrega latencia por objeto |
| Costo | Inversión inicial en 4+ servidores y discos, dos ubicaciones, enlaces y operación 24×7 con un equipo de 4 personas | ≈ USD 0,023/GB-mes en S3 Standard: ≈ USD 20/mes por copia el año 1 (≈ 850 GB) + transferencia entre regiones | Igual que B + 3 instancias pequeñas para Vault/KES. Encaja en el tope de USD 700/mes |
| Recuperación ante desastres | Requiere construir y probar un segundo sitio propio; el riesgo sísmico y eléctrico es común a ambas ciudades | Réplica entre regiones gestionada; RTO ≤ 4 h regional de la Tarea 1 | Igual que B. **Además**, hay que respaldar Vault fuera del sitio: sin la clave, la réplica no sirve |
| Custodia de claves | Total (local) | Del proveedor (AWS KMS) | **De LogiAndes**: raíz sellada con fragmentos en Ecuador. Riesgo residual: mientras está abierto, Vault guarda las claves en memoria de una VM de AWS |
| Coherencia con el ADR-0003 | Lo contradice (salir de AWS) | Total | Lo mantiene; solo cambia AWS KMS por Vault/KES para este almacenamiento |

## Decisión

Se adopta la **alternativa C**:

1. **Datos:** `documentos`, `evidencias` y `pg-backups` residen en **AWS us-east-1** (MinIO distribuido en el laboratorio; S3 o MinIO sobre EC2 en producción, ADR-0005b). Hay copia fuera del sitio en **us-east-2**: replicación de buckets para `documentos` y `evidencias`, y un **tercer repositorio pgBackRest** (`repo3`) con cuenta, clave de cifrado y clave KMS propias para los respaldos.
2. **Claves:** la cadena de confianza la controla LogiAndes. Clave raíz de Vault (Shamir 3 de 5) → clave Transit `kes-envoltura` → claves KMS por dominio (`clave-documentos-2`, `clave-evidencias`, `clave-respaldos`) → una clave de datos por objeto. Los **fragmentos de desellado se custodian en Ecuador** (5 personas, ninguna con 3 fragmentos). Las **instantáneas Raft de Vault** se guardan en us-east-2 y fuera de línea en Ecuador.
3. **Retención:** la de la tabla anterior. Una clave KMS solo se retira cuando el inventario de versiones confirma que ningún objeto ni versión la usa (procedimiento probado en `paso3-cifrado-rotacion`, paso F). Con Object Lock de 7 años, la clave anterior de `documentos` se **conserva** sin uso para cifrar hasta que venza la última versión bloqueada.
4. **Derechos de los titulares:** la eliminación anticipada de una evidencia se hace con la cuenta de administración y queda en la auditoría de MinIO. Los comprobantes tributarios no se eliminan antes de 7 años (obligación legal, excepción prevista en la LOPDP).

## Consecuencias

- ✅ Ni el proveedor de nube ni quien robe discos o instantáneas puede leer los objetos sin los fragmentos: se probó que con Vault sellado fallan las lecturas y las escrituras.
- ✅ Se mantiene el ADR-0003 (región, AZ, DR, presupuesto). Solo cambia el custodio de las claves.
- ⚠️ **Disponibilidad ligada a Vault:** si Vault se sella (reinicio, parche), los objetos cifrados quedan inaccesibles hasta que 3 custodios lo desellen. En la prueba, del reinicio al servicio restablecido pasaron 57 s, incluidas las esperas deliberadas; con custodios reales, el tiempo lo marca su disponibilidad. Mitigación: Vault en 3 nodos Raft en 3 AZ (un solo nodo en el laboratorio) y desellado automático con un KMS externo como evolución. Esto requiere su propio ADR, porque devuelve parte de la custodia a un tercero.
- ⚠️ **Perder Vault y sus instantáneas equivale a perder los datos.** La instantánea Raft forma parte del respaldo obligatorio, con la misma criticidad que `pg-backups`, y se prueba en cada simulacro (runbook `docs/runbooks/gestion-de-claves.md`).
- ⚠️ La réplica en us-east-2 necesita que Vault/KES esté disponible en esa región (réplica de rendimiento de Vault o restauración de la instantánea).
- 🔁 Se revisa si la autoridad de protección de datos emite una lista de países adecuados que excluya a EE. UU., o si un cliente corporativo exige residencia local. En ese caso, la alternativa A para `documentos` sería la primera en evaluarse.

## Verificación

| Comprobación | Resultado (2026-12-26) | Evidencia |
|---|---|---|
| Objetos cifrados en disco | 0 apariciones del texto de la guía en las 4 unidades, frente a 200 en un bucket sin cifrar | `paso3-cifrado-rotacion/02-en-disco.txt` |
| Clave KMS fuera de MinIO | Guardada en Vault KV como `vault:v1:…` (envuelta por Transit) | `03-claves-en-vault.txt` |
| Vault sellado = sin acceso | Escritura: `failed to generate data key`. Lectura: `failed to decrypt ciphertext` | `paso3-desellado/02-sellado.txt` |
| Recuperación de una clave | Restaurar la instantánea Raft devuelve el acceso a la versión cifrada con la clave retirada | `07-recuperacion-clave.txt` |
| Respaldos en el nuevo repositorio | Completo + `verify` (1 280/1 280 archivos válidos) + restauración con huella idéntica | `paso4-respaldos/` |
