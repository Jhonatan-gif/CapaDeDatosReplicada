variable "region" {
  description = "Región de AWS (ADR-0003: us-east-1)."
  type        = string
  default     = "us-east-1"
}

variable "zonas" {
  description = "Zonas de disponibilidad distintas de la misma región (ADR-0002: multi-AZ)."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "admin_cidr" {
  description = "IP pública del administrador en /32 (curl -s https://checkip.amazonaws.com)."
  type        = string
}

variable "ssh_public_key_path" {
  description = "Ruta local de la clave PÚBLICA SSH (la privada nunca se referencia)."
  type        = string
  default     = "~/.ssh/logiandes_ed25519.pub"
}

variable "tipo_instancia" {
  description = "Tipo de instancia EC2 (capa gratuita: t3.micro)."
  type        = string
  default     = "t3.micro"
}

variable "nodos_por_zona" {
  description = "Nodos de aplicación por zona (>= 2 nodos en total con dos zonas)."
  type        = number
  default     = 1
}

variable "lb_tipo" {
  description = "\"haproxy\" (instancia, menor costo) o \"alb\" (gestionado, multi-AZ)."
  type        = string
  default     = "haproxy"
}

variable "lb_reintentos" {
  description = "Reintentos de HAProxy con redispatch a otro nodo (0 para medir fallas sin enmascarar)."
  type        = number
  default     = 1
}

variable "health_check" {
  description = "Health check sobre /healthz; detección teórica = interval x unhealthy_threshold."
  type = object({
    path                = string
    interval            = number
    unhealthy_threshold = number
    healthy_threshold   = optional(number, 2)
    timeout             = optional(number, 2)
  })
  default = { path = "/healthz", interval = 10, unhealthy_threshold = 2 }
}

# tflint-ignore: terraform_unused_declarations
variable "state_passphrase" {
  description = "Passphrase (>= 16 caracteres) del cifrado del estado. Solo por TF_VAR_state_passphrase."
  type        = string
  sensitive   = true
}
