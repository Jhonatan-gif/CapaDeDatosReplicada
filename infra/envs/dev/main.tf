###############################################################################
# Entorno dev de LogiAndes — composición de módulos (Brikman, cap. 3)
###############################################################################

locals {
  nombre = "logiandes-dev"
}

module "network" {
  source = "../../modules/network"

  nombre     = local.nombre
  region     = var.region
  cidr       = "10.0.0.0/16"
  zonas      = var.zonas
  admin_cidr = var.admin_cidr # IP pública del administrador (/32)
}

module "compute" {
  source = "../../modules/compute"

  nombre            = local.nombre
  vpc_id            = module.network.vpc_id
  subredes_app      = module.network.subredes_app
  subred_publica    = module.network.subred_publica
  subredes_publicas = module.network.subredes_publicas
  sg_ids            = module.network.sg_ids

  # >= 2 nodos en total (una zona por subred de aplicación); solo la clave PÚBLICA.
  nodos_por_zona      = var.nodos_por_zona
  tipo_instancia      = var.tipo_instancia
  ssh_public_key      = file(pathexpand(var.ssh_public_key_path))
  app_cloud_init_path = "${path.module}/cloud-init.yaml"
  health_check        = var.health_check
  lb_tipo             = var.lb_tipo
  lb_reintentos       = var.lb_reintentos
}
