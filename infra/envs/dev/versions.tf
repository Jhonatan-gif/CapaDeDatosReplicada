terraform {
  required_version = ">= 1.10.0" # OpenTofu >= 1.10

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Proyecto      = "LogiAndes"
      Entorno       = "dev"
      GestionadoPor = "OpenTofu"
      Repositorio   = "logiandes-tipan"
    }
  }
}
