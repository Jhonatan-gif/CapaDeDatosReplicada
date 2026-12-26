# Runbook · Gestión de claves del almacenamiento de objetos

Alcance: Vault (raíz), KES (servicio de claves de MinIO) y claves KMS por bucket. Cada procedimiento se ejecutó en el laboratorio el 2026-12-26; la evidencia está en `storage/evidencias/`.

## 0. Jerarquía de claves

```
Fragmentos Shamir (5 custodios, umbral 3)      ── fuera de cualquier sistema, en Ecuador
        │ reconstruyen
Clave raíz de Vault (root key)                 ── solo en memoria de Vault mientras está DESELLADO
        │ descifra
Keyring / barrera de Vault                     ── cifra todo el almacenamiento Raft de Vault
        │ protege
Clave Transit "kes-envoltura" (AES-256-GCM96)  ── no exportable, sin respaldo en claro
        │ envuelve
Claves KMS por dominio (KV kv/logiandes/*)     ── clave-documentos-2, clave-evidencias, clave-respaldos, clave-minio-sistema
        │ KES genera y descifra, con mTLS y política "minio"
Clave de datos (DEK) única por objeto          ── la guarda MinIO, sellada, en los metadatos del objeto (xl.meta)
        │ cifra
Objeto (y cada versión) en las 4 unidades con EC:2
```

Para `pg-backups` hay una capa más, independiente de la anterior: pgBackRest cifra cada archivo con AES-256-CBC (`repo2-cipher-pass`) **antes** de enviarlo. El bucket recibe datos ya cifrados (`Salted__…`) y MinIO vuelve a cifrarlos con `clave-respaldos`.

Quién puede qué:

| Identidad | Dónde | Puede | No puede |
|---|---|---|---|
| MinIO (cert. `minio-almacen`) | KES, política `minio` | crear, generar y descifrar claves `clave-*` | **borrar** claves (deny `/v1/key/delete/*`) |
| Operador de claves (cert. `operador-claves`) | KES, admin | todo, incluido retirar claves | — (uso excepcional, con registro de auditoría) |
| KES (AppRole `kes`) | Vault, política `kes` | leer y escribir `kv/logiandes/*`, cifrar y descifrar con `kes-envoltura` | leer, rotar o borrar la clave Transit; cualquier otra ruta |
| Operador de respaldos de Vault | Vault, política `operador-respaldo` | `sys/storage/raft/snapshot` (token de 10 min) | todo lo demás |
| Token raíz | Vault | todo | en producción se revoca tras la configuración y se regenera con `operator generate-root` (3 fragmentos) |

## 1. Desellado tras un reinicio

**Síntomas:** `vault status` muestra `Sealed true`. El contenedor `kes` termina con `Code: 503 … Vault is sealed`. MinIO responde `failed to generate data key with KMS key` (escritura) o `failed to decrypt ciphertext with KMS key` (lectura). Los datos no se pierden: quedan inaccesibles, que es el comportamiento seguro esperado.

**Orden obligatorio:** Vault → desellar → KES → (MinIO ya estaba en marcha y se recupera solo).

1. Confirmar que es un reinicio legítimo (cambio planificado, corte de energía). Si no lo es, tratarlo como incidente de seguridad antes de desellar.
2. Convocar a 3 de los 5 custodios. Cada uno, por separado y sin compartir su fragmento:
   ```
   vault operator unseal          # pide el fragmento sin eco en pantalla
   ```
   En el laboratorio: `storage/scripts/vault-desellar.sh 2 4 5` (lee los fragmentos de `.secretos/vault/`).
3. Comprobar: `vault status` → `Sealed false`.
4. Arrancar KES: `docker compose up -d kes` (en producción, el servicio se reinicia solo al fallar).
5. Verificar: `mc admin kms key status logiandes clave-evidencias` → Encryption ✔ / Decryption ✔. Leer un objeto conocido y subir uno de prueba.

Resultado de la prueba: lectura y escritura fallaron mientras Vault estuvo sellado y volvieron con los custodios 2, 4 y 5. Del reinicio al servicio restablecido pasaron 57 s, incluidas las esperas del script (`paso3-desellado`).

## 2. Rotación de la clave de un bucket (sin pérdida de acceso)

1. Crear la clave nueva: `mc admin kms key create logiandes clave-documentos-2`.
2. Hacerla la clave por defecto: `mc encrypt set sse-kms clave-documentos-2 logiandes/documentos`.
3. Verificar que lo nuevo la usa: subir un objeto y ejecutar `mc stat` → `Encryption: SSE-KMS (arn:aws:kms:clave-documentos-2)`.
4. Verificar que lo viejo se sigue leyendo: `mc stat` del objeto anterior muestra `clave-documentos`, y su sha256 coincide con el original.
5. (Opcional) Re-cifrar lo actual: `storage/scripts/reencriptar-bucket.sh documentos clave-documentos clave-documentos-2`. Copia cada objeto sobre sí mismo. **La versión anterior queda como versión no actual cifrada con la clave vieja.**
6. Actualizar `storage/scripts/configurar-minio.sh` solo si cambia el nombre base. El script no revierte una clave ya asignada.

## 3. Retiro de una clave

**Nunca** retirar una clave sin estos pasos. Un retiro prematuro probado en el laboratorio dejó ilegible una versión (`key with given key ID does not exist`).

1. **Inventario:** listar todas las versiones de todos los buckets con su clave (`prueba-cifrado-rotacion.sh`, paso F). Debe salir **0 versiones** con la clave a retirar.
2. Si quedan versiones no actuales, hay dos caminos: esperar a que la regla ILM las expire (documentos: 90 días), o eliminarlas con la cuenta de administración si no hay obligación de conservarlas. **Con Object Lock (comprobantes, 7 años) no se retira la clave hasta que venza el bloqueo.**
3. **Respaldo de Vault** inmediatamente antes (sección 4.1).
4. Retirar con la identidad del operador: `kes key rm clave-documentos`. MinIO no puede hacerlo: su política lo niega.
5. Verificar que todos los objetos actuales siguen legibles (sha256).

## 4. Respaldo y recuperación de claves

### 4.1 Respaldo (diario y antes de cada retiro o cambio)

```
T=$(vault token create -policy=operador-respaldo -ttl=10m -field=token)
VAULT_TOKEN=$T vault operator raft snapshot save vault-AAAAMMDD.snap
VAULT_TOKEN=$T vault token revoke -self
```

La instantánea va cifrada por la barrera de Vault: sin 3 fragmentos no sirve de nada. Se guardan copias en us-east-2 y fuera de línea en Ecuador. Se conservan al menos tanto tiempo como el dato más largo cifrado con alguna clave que contengan (7 años).

### 4.2 Recuperación de una clave borrada por error

1. Detener las escrituras que la usarían (no es necesario si ya no es la clave por defecto).
2. Restaurar la instantánea previa al borrado: `vault operator raft snapshot restore vault-AAAAMMDD.snap`. **Ojo:** devuelve todo Vault a ese momento; las claves creadas después se pierden. Si las hay, restaurar en un Vault temporal y copiar solo la entrada `kv/logiandes/<clave>`, que va envuelta con la misma `kes-envoltura`.
3. Verificar con `kes key ls` y leyendo la versión afectada.

Resultado de la prueba: tras restaurar, la versión ilegible volvió a leerse con el sha256 original (`07-recuperacion-clave.txt`).

### 4.3 Pérdida de fragmentos o de custodios

- Con 3 o más fragmentos disponibles: `vault operator rekey` para emitir 5 nuevos y redistribuirlos (por ejemplo, al salir un custodio de la empresa).
- Con menos de 3: Vault y todo lo cifrado con él son **irrecuperables**. Por eso hay 5 custodios para un umbral de 3, sin que nunca dos de ellos viajen juntos.

## 5. Compromiso de una credencial

| Credencial | Acción |
|---|---|
| Cuenta de servicio de MinIO | `mc admin user disable`, emitir un secreto nuevo y revisar la auditoría de MinIO. El versionado permite recuperar objetos sobrescritos |
| `secret_id` de KES | `vault write -f auth/approle/role/kes/secret-id/destroy …`, emitir uno nuevo en `.secretos/kes_vault_secret_id` y reiniciar KES. El `secret_id` solo sirve desde 10.0.23.20/32 |
| Certificado de cliente de MinIO ante KES | Emitir otro certificado; la identidad cambia y KES la recalcula al arrancar. Reiniciar KES y MinIO |
| Fragmento Shamir | `vault operator rekey` con 3 fragmentos válidos |
