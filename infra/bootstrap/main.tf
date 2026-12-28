###############################################################################
# Bootstrap (se ejecuta UNA vez): bucket del estado remoto + alerta de presupuesto.
# Su propio estado es local (bootstrap/terraform.tfstate, excluido por .gitignore)
# y también se cifra con la misma passphrase (TF_VAR_state_passphrase).
###############################################################################

terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
  }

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
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Proyecto = "LogiAndes", Entorno = "bootstrap", GestionadoPor = "OpenTofu" }
  }
}

data "aws_caller_identity" "actual" {}

resource "aws_s3_bucket" "tfstate" {
  bucket = "logiandes-tipan-tfstate-${data.aws_caller_identity.actual.account_id}"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket                  = aws_s3_bucket.tfstate.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Solo conexiones TLS.
resource "aws_s3_bucket_policy" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenegarSinTLS"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.tfstate.arn, "${aws_s3_bucket.tfstate.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.tfstate]
}

# Alerta de presupuesto (la tarea exige configurarla ANTES de desplegar).
resource "aws_budgets_budget" "mensual" {
  name         = "logiandes-dev-mensual"
  budget_type  = "COST"
  limit_amount = tostring(var.presupuesto_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 50
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.email_alertas]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.email_alertas]
  }
}

variable "region" {
  description = "Región del bucket de estado."
  type        = string
  default     = "us-east-1"
}

variable "presupuesto_usd" {
  description = "Presupuesto mensual del laboratorio en USD."
  type        = number
  default     = 10
}

variable "email_alertas" {
  description = "Correo que recibe las alertas de presupuesto (TF_VAR_email_alertas)."
  type        = string
}

# tflint-ignore: terraform_unused_declarations
variable "state_passphrase" {
  description = "Passphrase del cifrado del estado (TF_VAR_state_passphrase)."
  type        = string
  sensitive   = true
}

output "bucket" {
  description = "Nombre del bucket para tofu init -backend-config=\"bucket=...\"."
  value       = aws_s3_bucket.tfstate.bucket
}
