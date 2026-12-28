output "lb_direccion" {
  description = "Dirección del balanceador para el monitor (export LB=...)."
  value       = module.compute.lb_direccion
}

output "bastion_ip" {
  description = "IP pública del bastión."
  value       = module.compute.bastion_ip
}

output "nodos_app" {
  description = "Nodos de aplicación por nombre, con zona e IP privada."
  value       = module.compute.nodos_app
}

output "haproxy_ip_privada" {
  description = "IP privada de HAProxy (consultar /stats vía bastión)."
  value       = module.compute.haproxy_ip_privada
}

output "tiempo_deteccion_teorico_s" {
  description = "interval x unhealthy_threshold."
  value       = module.compute.tiempo_deteccion_teorico_s
}

output "ssh_config" {
  description = "Pegar en ~/.ssh/config: tofu output -raw ssh_config >> ~/.ssh/config"
  value       = module.compute.ssh_config
}

output "subredes" {
  description = "CIDR por capa y zona (evidencia de la segmentación)."
  value = {
    app   = { for z, s in module.network.subredes_app : z => s.cidr }
    datos = { for z, s in module.network.subredes_datos : z => s.cidr }
  }
}
