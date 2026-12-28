output "vpc_id" {
  description = "ID de la VPC."
  value       = aws_vpc.this.id
}

output "subred_publica" {
  description = "Subred pública principal (primera zona): aloja el bastión y el balanceador HAProxy."
  value       = { id = aws_subnet.publica[var.zonas[0]].id, cidr = aws_subnet.publica[var.zonas[0]].cidr_block, zona = var.zonas[0] }
}

output "subredes_publicas" {
  description = "Todas las subredes públicas por zona (el ALB opcional requiere dos zonas)."
  value       = { for z, s in aws_subnet.publica : z => { id = s.id, cidr = s.cidr_block } }
}

output "subredes_app" {
  description = "Subredes privadas de aplicación por zona."
  value       = { for z, s in aws_subnet.app : z => { id = s.id, cidr = s.cidr_block } }
}

output "subredes_datos" {
  description = "Subredes de datos sin salida a Internet, por zona (Tarea 3)."
  value       = { for z, s in aws_subnet.datos : z => { id = s.id, cidr = s.cidr_block } }
}

output "sg_ids" {
  description = "IDs de los grupos de seguridad por rol."
  value = {
    lb      = aws_security_group.lb.id
    bastion = aws_security_group.bastion.id
    app     = aws_security_group.app.id
    datos   = aws_security_group.datos.id
  }
}
