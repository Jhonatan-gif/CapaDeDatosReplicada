###############################################################################
# Estado remoto en S3 con bloqueo nativo (use_lockfile) y cifrado del estado.
# - Sin credenciales en el código: AWS_PROFILE / AWS_ACCESS_KEY_ID por variables de entorno.
# - El nombre del bucket se entrega en `tofu init -backend-config="bucket=..."`
#   (lo crea infra/bootstrap con versionado, cifrado SSE y bloqueo de acceso público).
# - Requiere OpenTofu >= 1.10 (use_lockfile en S3 y bloque encryption).
###############################################################################
terraform {
  backend "s3" {
    key          = "dev/infra.tfstate"
    region       = "us-east-1"
    encrypt      = true # cifrado del objeto en S3 (SSE)
    use_lockfile = true # bloqueo del estado mediante dev/infra.tfstate.tflock
  }

  # OpenTofu: cifrado del estado y de los planes en el cliente (AES-GCM, clave derivada con PBKDF2).
  # La passphrase llega con TF_VAR_state_passphrase; nunca se versiona.
  encryption {
    key_provider "pbkdf2" "clave" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "cifrado" {
      keys = key_provider.pbkdf2.clave
    }

    state {
      method   = method.aes_gcm.cifrado
      enforced = true
    }

    plan {
      method   = method.aes_gcm.cifrado
      enforced = true
    }
  }
}
