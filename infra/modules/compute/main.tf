###############################################################################
# Módulo compute — nodos de aplicación redundantes, bastión y balanceador
###############################################################################

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  tags  = merge({ Proyecto = "LogiAndes", Entorno = "dev", GestionadoPor = "OpenTofu" }, var.etiquetas)
  zonas = sort(keys(var.subredes_app))

  # Un mapa plano de nodos: "nodo-app-<n>-<zona>" => { zona, subred, ip fija }.
  # La IP privada fija (.10, .11, ...) permite que un nodo recreado vuelva con la misma
  # dirección, de modo que el balanceador lo reincorpora sin cambiar su configuración.
  nodos = merge([
    for zi, z in local.zonas : {
      for n in range(var.nodos_por_zona) :
      "nodo-app-${zi * var.nodos_por_zona + n + 1}-${z}" => {
        zona      = z
        subred_id = var.subredes_app[z].id
        ip        = cidrhost(var.subredes_app[z].cidr, 10 + n)
      }
    }
  ]...)

  # Fuente única del endurecimiento de SSH, reutilizada por todas las plantillas.
  sshd_hardening = templatefile("${path.module}/templates/sshd-hardening.conf.tftpl", {
    admin_user     = var.admin_user
    tcp_forwarding = "no"
  })
  sshd_hardening_bastion = templatefile("${path.module}/templates/sshd-hardening.conf.tftpl", {
    admin_user     = var.admin_user
    tcp_forwarding = "yes" # necesario para ProxyJump (ssh -J)
  })

  ami_id = data.aws_ssm_parameter.al2023.insecure_value # parámetro público de tipo String
}

# ------------------------------------------------------ Nodos de aplicación ---

resource "aws_instance" "app" {
  for_each = local.nodos

  ami                         = local.ami_id
  instance_type               = var.tipo_instancia
  subnet_id                   = each.value.subred_id
  private_ip                  = each.value.ip
  vpc_security_group_ids      = [var.sg_ids.app]
  associate_public_ip_address = false

  user_data = templatefile(var.app_cloud_init_path, {
    nodo           = each.key
    zona           = each.value.zona
    puerto         = var.puerto_app
    health_path    = var.health_check.path
    admin_user     = var.admin_user
    ssh_public_key = trimspace(var.ssh_public_key)
    sshd_hardening = local.sshd_hardening
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens   = "required" # IMDSv2 obligatorio
    http_endpoint = "enabled"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
    encrypted   = true
  }

  lifecycle {
    ignore_changes = [ami] # una AMI nueva no fuerza el reemplazo de nodos sanos
  }

  tags = merge(local.tags, { Name = each.key, Rol = "app", Zona = each.value.zona })
}

# ------------------------------------------------------------------ Bastión ---

resource "aws_instance" "bastion" {
  ami                         = local.ami_id
  instance_type               = var.tipo_instancia
  subnet_id                   = var.subred_publica.id
  vpc_security_group_ids      = [var.sg_ids.bastion]
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/templates/bastion.yaml.tftpl", {
    admin_user     = var.admin_user
    ssh_public_key = trimspace(var.ssh_public_key)
    sshd_hardening = local.sshd_hardening_bastion
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
    encrypted   = true
  }

  lifecycle {
    ignore_changes = [ami]
  }

  tags = merge(local.tags, { Name = "${var.nombre}-bastion", Rol = "bastion" })
}
