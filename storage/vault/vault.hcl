# Vault · LogiAndes · almacén raíz de las claves del almacenamiento de objetos
# Modo servidor (NO dev): almacenamiento persistente Raft y listener solo TLS.
# Al arrancar queda SELLADO; se abre con 3 de 5 fragmentos Shamir (ver docs/runbooks/vault-desellado.md).

ui            = false
disable_mlock = true            # contenedor sin IPC_LOCK; en producción: habilitar mlock o swap cifrado

storage "raft" {
  path    = "/vault/file"
  node_id = "vault1"
}

listener "tcp" {
  address         = "0.0.0.0:8200"
  cluster_address = "0.0.0.0:8201"
  tls_cert_file   = "/vault/tls/vault.crt"
  tls_key_file    = "/vault/tls/vault.key"
  tls_min_version = "tls12"
}

api_addr     = "https://vault.claves.logiandes.local:8200"
cluster_addr = "https://vault.claves.logiandes.local:8201"
log_level    = "info"
