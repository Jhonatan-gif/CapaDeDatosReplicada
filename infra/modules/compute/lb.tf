###############################################################################
# Balanceador: HAProxy en instancia pequeña (por defecto) o ALB gestionado
###############################################################################

# ---------------------------------------------------------- Opción HAProxy ---

resource "aws_instance" "haproxy" {
  count = var.lb_tipo == "haproxy" ? 1 : 0

  ami                         = local.ami_id
  instance_type               = var.tipo_instancia
  subnet_id                   = var.subred_publica.id
  vpc_security_group_ids      = [var.sg_ids.lb]
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/templates/haproxy.yaml.tftpl", {
    admin_user     = var.admin_user
    ssh_public_key = trimspace(var.ssh_public_key)
    sshd_hardening = local.sshd_hardening
    haproxy_cfg    = templatefile("${path.module}/templates/haproxy.cfg.tftpl", {
      puerto   = var.puerto_app
      hc       = var.health_check
      retries  = var.lb_reintentos
      backends = [for k, n in local.nodos : { nombre = k, ip = n.ip }]
    })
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

  tags = merge(local.tags, { Name = "${var.nombre}-haproxy", Rol = "balanceador" })
}

# --------------------------------------------------------------- Opción ALB ---
# Elimina el punto único de falla del balanceador (multi-AZ gestionado), con costo.
# Solo publica HTTP:80; HTTPS:443 requiere un certificado de ACM sobre un dominio propio.

resource "aws_lb" "alb" {
  count = var.lb_tipo == "alb" ? 1 : 0

  name               = "${var.nombre}-alb"
  load_balancer_type = "application"
  internal           = false
  security_groups    = [var.sg_ids.lb]
  subnets            = [for s in var.subredes_publicas : s.id]

  drop_invalid_header_fields = true

  tags = merge(local.tags, { Name = "${var.nombre}-alb" })
}

resource "aws_lb_target_group" "app" {
  count = var.lb_tipo == "alb" ? 1 : 0

  name                 = "${var.nombre}-tg-app"
  port                 = var.puerto_app
  protocol             = "HTTP"
  vpc_id               = var.vpc_id
  target_type          = "instance"
  deregistration_delay = 5

  health_check {
    path                = var.health_check.path
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = var.health_check.interval
    timeout             = var.health_check.timeout
    unhealthy_threshold = var.health_check.unhealthy_threshold
    healthy_threshold   = var.health_check.healthy_threshold
  }

  tags = local.tags
}

resource "aws_lb_target_group_attachment" "app" {
  for_each = { for k, i in aws_instance.app : k => i.id if var.lb_tipo == "alb" }

  target_group_arn = aws_lb_target_group.app[0].arn
  target_id        = each.value
  port             = var.puerto_app
}

resource "aws_lb_listener" "http" {
  count = var.lb_tipo == "alb" ? 1 : 0

  load_balancer_arn = aws_lb.alb[0].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app[0].arn
  }
}
