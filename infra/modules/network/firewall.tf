###############################################################################
# Grupos de seguridad — matriz de flujos de la Tabla 2 (mínimo privilegio)
#
# Origen                    Destino           Puerto   Regla(s)
# Internet 0.0.0.0/0        Balanceador       80, 443  lb_http, lb_https
# IP admin /32              Bastión           22       bastion_ssh_admin
# Balanceador               Nodos de app      8080     app_desde_lb  (+ lb_a_app)
# Bastión                   Nodos de app      22       app_ssh_desde_bastion (+ bastion_a_app)
# Bastión                   HAProxy           22       lb_ssh_desde_bastion (+ bastion_a_lb)  [adicional,
#                                                       administrar el LB; no existe si lb_tipo = "alb"]
# Subredes de app           Subred de datos   5432     datos_desde_app (+ app_a_datos)
# Cualquier otro            Cualquier destino  —       denegado (los SG no tienen reglas implícitas de permiso
#                                                       y las reglas de salida por defecto se eliminan)
#
# Única salida adicional: 443/TCP hacia la lista de prefijos de S3 (endpoint de gateway)
# para instalar paquetes de Amazon Linux 2023 sin NAT ni salida general a Internet.
###############################################################################

resource "aws_security_group" "lb" {
  name        = "${var.nombre}-sg-lb"
  description = "Balanceador: 80/443 desde Internet; salida solo hacia los nodos de app"
  vpc_id      = aws_vpc.this.id
  tags        = merge(local.tags, { Name = "${var.nombre}-sg-lb" })
}

resource "aws_security_group" "bastion" {
  name        = "${var.nombre}-sg-bastion"
  description = "Bastion: 22 solo desde la IP del administrador"
  vpc_id      = aws_vpc.this.id
  tags        = merge(local.tags, { Name = "${var.nombre}-sg-bastion" })
}

resource "aws_security_group" "app" {
  name        = "${var.nombre}-sg-app"
  description = "Nodos de app: 8080 desde el LB y 22 desde el bastion"
  vpc_id      = aws_vpc.this.id
  tags        = merge(local.tags, { Name = "${var.nombre}-sg-app" })
}

resource "aws_security_group" "datos" {
  name        = "${var.nombre}-sg-datos"
  description = "Reservado PostgreSQL (Tarea 3): 5432 solo desde los nodos de app"
  vpc_id      = aws_vpc.this.id
  tags        = merge(local.tags, { Name = "${var.nombre}-sg-datos" })
}

# --------------------------------------------------------------- Entradas ---

resource "aws_vpc_security_group_ingress_rule" "lb_http" {
  security_group_id = aws_security_group.lb.id
  description       = "Trafico de usuarios HTTP"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_ingress_rule" "lb_https" {
  security_group_id = aws_security_group.lb.id
  description       = "Trafico de usuarios HTTPS"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "bastion_ssh_admin" {
  security_group_id = aws_security_group.bastion.id
  description       = "SSH administrativo solo desde la IP del administrador"
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_ingress_rule" "app_desde_lb" {
  security_group_id            = aws_security_group.app.id
  description                  = "Trafico de aplicacion y health checks desde el balanceador"
  referenced_security_group_id = aws_security_group.lb.id
  ip_protocol                  = "tcp"
  from_port                    = var.puerto_app
  to_port                      = var.puerto_app
}

resource "aws_vpc_security_group_ingress_rule" "app_ssh_desde_bastion" {
  security_group_id            = aws_security_group.app.id
  description                  = "SSH via ProxyJump solo desde el bastion"
  referenced_security_group_id = aws_security_group.bastion.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_ingress_rule" "lb_ssh_desde_bastion" {
  security_group_id            = aws_security_group.lb.id
  description                  = "SSH administrativo a HAProxy solo desde el bastion"
  referenced_security_group_id = aws_security_group.bastion.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_ingress_rule" "datos_desde_app" {
  security_group_id            = aws_security_group.datos.id
  description                  = "PostgreSQL reservado para la Tarea 3"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.puerto_datos
  to_port                      = var.puerto_datos
}

# ----------------------------------------------------------------- Salidas ---
# Al declarar reglas de salida explícitas, el SG deja de permitir "todo" hacia afuera.

resource "aws_vpc_security_group_egress_rule" "lb_a_app" {
  security_group_id            = aws_security_group.lb.id
  description                  = "Reenvio y health checks hacia los nodos de app"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.puerto_app
  to_port                      = var.puerto_app
}

resource "aws_vpc_security_group_egress_rule" "bastion_a_app" {
  security_group_id            = aws_security_group.bastion.id
  description                  = "SSH hacia los nodos de app (ProxyJump)"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_egress_rule" "bastion_a_lb" {
  security_group_id            = aws_security_group.bastion.id
  description                  = "SSH hacia HAProxy (administracion)"
  referenced_security_group_id = aws_security_group.lb.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_egress_rule" "app_a_datos" {
  for_each = aws_subnet.datos

  security_group_id = aws_security_group.app.id
  description       = "PostgreSQL hacia la subred de datos ${each.key}"
  cidr_ipv4         = each.value.cidr_block
  ip_protocol       = "tcp"
  from_port         = var.puerto_datos
  to_port           = var.puerto_datos
}

# Paquetes del sistema (dnf) a través del endpoint de S3, para LB, bastión y nodos.
resource "aws_vpc_security_group_egress_rule" "repos_s3" {
  for_each = {
    lb      = aws_security_group.lb.id
    bastion = aws_security_group.bastion.id
    app     = aws_security_group.app.id
  }

  security_group_id = each.value
  description       = "HTTPS a repositorios AL2023 via endpoint S3"
  prefix_list_id    = aws_vpc_endpoint.s3.prefix_list_id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
