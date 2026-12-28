variable "nombre" {
  description = "Prefijo de nombres y etiquetas de los recursos (p. ej., logiandes-dev)."
  type        = string
}

variable "vpc_id" {
  description = "ID de la VPC (requerido por el grupo de destinos del ALB opcional)."
  type        = string
}

variable "subredes_app" {
  description = "Subredes privadas de aplicación por zona: { zona = { id, cidr } }. Se crea un grupo de nodos por zona."
  type        = map(object({ id = string, cidr = string }))

  validation {
    condition     = length(var.subredes_app) >= 2
    error_message = "Se requieren subredes de aplicación en al menos dos zonas."
  }
}

variable "subred_publica" {
  description = "Subred pública donde se ubican el bastión y el balanceador HAProxy: { id, cidr, zona }."
  type        = object({ id = string, cidr = string, zona = string })
}

variable "subredes_publicas" {
  description = "Subredes públicas por zona; solo se usan cuando lb_tipo = \"alb\"."
  type        = map(object({ id = string, cidr = string }))
  default     = {}
}

variable "sg_ids" {
  description = "IDs de los grupos de seguridad por rol (salida del módulo network)."
  type        = object({ lb = string, bastion = string, app = string, datos = string })
}

variable "nodos_por_zona" {
  description = "Número de nodos de aplicación por zona (total = zonas x nodos_por_zona)."
  type        = number
  default     = 1

  validation {
    condition     = var.nodos_por_zona >= 1 && var.nodos_por_zona <= 5
    error_message = "nodos_por_zona debe estar entre 1 y 5."
  }
}

variable "tipo_instancia" {
  description = "Tipo de instancia EC2 para nodos, bastión y HAProxy (elegible para la capa gratuita)."
  type        = string
  default     = "t3.micro"
}

variable "ssh_public_key" {
  description = "Contenido de la clave pública SSH del usuario administrador (nunca la clave privada)."
  type        = string

  validation {
    condition     = can(regex("^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256) ", var.ssh_public_key))
    error_message = "ssh_public_key debe ser una clave pública OpenSSH (ssh-ed25519, ssh-rsa o ecdsa)."
  }
}

variable "admin_user" {
  description = "Único usuario autorizado por SSH (AllowUsers)."
  type        = string
  default     = "deploy"
}

variable "puerto_app" {
  description = "Puerto del servicio HTTP de prueba en los nodos."
  type        = number
  default     = 8080
}

variable "app_cloud_init_path" {
  description = "Ruta de la plantilla cloud-init de los nodos de aplicación (endurecimiento SSH y servicio de prueba)."
  type        = string
}

variable "health_check" {
  description = "Health check del balanceador. Tiempo de detección teórico = interval x unhealthy_threshold (< 30 s)."
  type = object({
    path                = string
    interval            = number
    unhealthy_threshold = number
    healthy_threshold   = optional(number, 2)
    timeout             = optional(number, 2)
  })

  validation {
    condition     = var.health_check.interval * var.health_check.unhealthy_threshold < 30
    error_message = "interval x unhealthy_threshold debe ser menor que 30 s para retirar un nodo caído en menos de 30 s."
  }

  validation {
    condition     = var.health_check.timeout < var.health_check.interval
    error_message = "timeout debe ser menor que interval."
  }
}

variable "lb_tipo" {
  description = "Tipo de balanceador: \"haproxy\" (instancia pequeña, menor costo) o \"alb\" (Application Load Balancer gestionado, multi-AZ)."
  type        = string
  default     = "haproxy"

  validation {
    condition     = contains(["haproxy", "alb"], var.lb_tipo)
    error_message = "lb_tipo debe ser \"haproxy\" o \"alb\"."
  }
}

variable "lb_reintentos" {
  description = "HAProxy: reintentos con redispatch hacia otro nodo cuando falla la conexión (0 = sin reintentos)."
  type        = number
  default     = 1
}

variable "etiquetas" {
  description = "Etiquetas comunes adicionales."
  type        = map(string)
  default     = {}
}
