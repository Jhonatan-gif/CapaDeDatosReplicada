# Política de Vault para KES (AppRole "kes"): mínimo privilegio.
# - Solo el prefijo logiandes/ del motor KV donde KES guarda las claves KMS (envueltas).
# - Solo cifrar/descifrar con la clave Transit "kes-envoltura" (no puede leerla, rotarla ni borrarla).
path "kv/logiandes"   { capabilities = ["list"] }
path "kv/logiandes/*" { capabilities = ["create", "read", "delete", "list"] }

path "transit/encrypt/kes-envoltura" { capabilities = ["update"] }
path "transit/decrypt/kes-envoltura" { capabilities = ["update"] }
