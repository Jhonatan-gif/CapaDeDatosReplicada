output "lb_direccion" {
  description = "Dirección pública del balanceador (IP de HAProxy o DNS del ALB)."
  value       = var.lb_tipo == "haproxy" ? aws_instance.haproxy[0].public_ip : aws_lb.alb[0].dns_name
}

output "bastion_ip" {
  description = "IP pública del bastión (único punto con SSH expuesto)."
  value       = aws_instance.bastion.public_ip
}

output "nodos_app" {
  description = "Nodos de aplicación: nombre => { id, zona, ip privada }."
  value       = { for k, i in aws_instance.app : k => { id = i.id, zona = i.availability_zone, ip = i.private_ip } }
}

output "haproxy_ip_privada" {
  description = "IP privada de HAProxy (para ssh -J y consultar /stats); null si se usa ALB."
  value       = var.lb_tipo == "haproxy" ? aws_instance.haproxy[0].private_ip : null
}

output "tiempo_deteccion_teorico_s" {
  description = "Tiempo teórico para retirar un nodo caído: interval x unhealthy_threshold."
  value       = var.health_check.interval * var.health_check.unhealthy_threshold
}

output "ssh_config" {
  description = "Bloque listo para ~/.ssh/config (acceso a los nodos vía ProxyJump por el bastión)."
  value = join("\n", concat(
    [
      "Host logiandes-bastion",
      "  HostName ${aws_instance.bastion.public_ip}",
      "  User ${var.admin_user}",
      "  IdentityFile ~/.ssh/logiandes_ed25519",
      "  IdentitiesOnly yes",
      "",
    ],
    flatten([
      for k, i in aws_instance.app : [
        "Host ${k}",
        "  HostName ${i.private_ip}",
        "  User ${var.admin_user}",
        "  IdentityFile ~/.ssh/logiandes_ed25519",
        "  IdentitiesOnly yes",
        "  ProxyJump logiandes-bastion",
        "",
      ]
    ])
  ))
}
