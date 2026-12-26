# Política del operador de respaldos de Vault: solo instantáneas Raft (recuperación de claves).
path "sys/storage/raft/snapshot" { capabilities = ["read"] }
