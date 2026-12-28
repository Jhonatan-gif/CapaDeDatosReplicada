###############################################################################
# Módulo network — VPC segmentada en tres capas (pública, aplicación, datos)
# Equivalencias con la Figura 1 de la Tarea 2:
#   pública   10.0.1.0/24 (zona A) + 10.0.2.0/24  (zona B, solo para el ALB opcional)
#   app       10.0.11.0/24 (zona A) + 10.0.12.0/24 (zona B)
#   datos     10.0.21.0/24 (zona A) + 10.0.22.0/24 (zona B, para el clúster PostgreSQL de la Tarea 3)
# Las subredes privadas NO tienen ruta 0.0.0.0/0: no hay NAT Gateway (costo y SPOF).
# Los paquetes del sistema se descargan de los repositorios de Amazon Linux 2023,
# que se sirven desde S3, a través de un VPC Gateway Endpoint (sin costo).
###############################################################################

locals {
  zonas = { for i, z in var.zonas : z => i }

  tags = merge({ Proyecto = "LogiAndes", Entorno = "dev", GestionadoPor = "OpenTofu" }, var.etiquetas)
}

resource "aws_vpc" "this" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.tags, { Name = "${var.nombre}-vpc" })
}

# Mínimo privilegio: el grupo de seguridad por defecto queda sin reglas.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id
  tags   = merge(local.tags, { Name = "${var.nombre}-default-sin-reglas" })
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = merge(local.tags, { Name = "${var.nombre}-igw" })
}

# ---------------------------------------------------------------- Subredes ---

resource "aws_subnet" "publica" {
  for_each = local.zonas

  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.key
  cidr_block              = cidrsubnet(var.cidr, 8, 1 + each.value)
  map_public_ip_on_launch = false # la IP pública se asigna explícitamente solo al bastión y al balanceador

  tags = merge(local.tags, { Name = "${var.nombre}-publica-${each.key}", Capa = "publica" })
}

resource "aws_subnet" "app" {
  for_each = local.zonas

  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = cidrsubnet(var.cidr, 8, 11 + each.value)

  tags = merge(local.tags, { Name = "${var.nombre}-app-${each.key}", Capa = "aplicacion" })
}

resource "aws_subnet" "datos" {
  for_each = local.zonas

  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = cidrsubnet(var.cidr, 8, 21 + each.value)

  tags = merge(local.tags, { Name = "${var.nombre}-datos-${each.key}", Capa = "datos" })
}

# ------------------------------------------------------------------- Rutas ---

resource "aws_route_table" "publica" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = merge(local.tags, { Name = "${var.nombre}-rt-publica" })
}

resource "aws_route_table_association" "publica" {
  for_each       = aws_subnet.publica
  subnet_id      = each.value.id
  route_table_id = aws_route_table.publica.id
}

# Sin ruta por defecto: solo tráfico local de la VPC y el prefijo de S3 (endpoint).
resource "aws_route_table" "app" {
  vpc_id = aws_vpc.this.id
  tags   = merge(local.tags, { Name = "${var.nombre}-rt-app-privada" })
}

resource "aws_route_table_association" "app" {
  for_each       = aws_subnet.app
  subnet_id      = each.value.id
  route_table_id = aws_route_table.app.id
}

# Subred de datos: sin salida a Internet ni al endpoint (solo tráfico local).
resource "aws_route_table" "datos" {
  vpc_id = aws_vpc.this.id
  tags   = merge(local.tags, { Name = "${var.nombre}-rt-datos-aislada" })
}

resource "aws_route_table_association" "datos" {
  for_each       = aws_subnet.datos
  subnet_id      = each.value.id
  route_table_id = aws_route_table.datos.id
}

# ------------------------------------------------ Endpoint de S3 (gateway) ---
# Permite a los nodos privados instalar paquetes (dnf) sin NAT Gateway.
# La política del endpoint limita el acceso a los repositorios de Amazon Linux 2023.

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.publica.id, aws_route_table.app.id]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "SoloRepositoriosAL2023"
      Effect    = "Allow"
      Principal = "*"
      Action    = ["s3:GetObject"]
      Resource  = ["arn:aws:s3:::al2023-repos-${var.region}-*/*"]
    }]
  })

  tags = merge(local.tags, { Name = "${var.nombre}-vpce-s3" })
}

# ------------------------------------------- NACL de la subred de datos ---
# Segunda capa (sin estado) además de los grupos de seguridad:
# solo 5432 desde las subredes de aplicación y las respuestas efímeras hacia ellas.

resource "aws_network_acl" "datos" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = [for s in aws_subnet.datos : s.id]

  dynamic "ingress" {
    for_each = { for k, s in aws_subnet.app : k => s.cidr_block }
    content {
      rule_no    = 100 + local.zonas[ingress.key]
      protocol   = "tcp"
      action     = "allow"
      cidr_block = ingress.value
      from_port  = var.puerto_datos
      to_port    = var.puerto_datos
    }
  }

  dynamic "egress" {
    for_each = { for k, s in aws_subnet.app : k => s.cidr_block }
    content {
      rule_no    = 100 + local.zonas[egress.key]
      protocol   = "tcp"
      action     = "allow"
      cidr_block = egress.value
      from_port  = 1024
      to_port    = 65535
    }
  }

  # Las reglas implícitas "*" de la NACL deniegan todo lo demás.
  tags = merge(local.tags, { Name = "${var.nombre}-nacl-datos" })
}
