variable "nombre" {
  description = "Prefijo de nombres y etiquetas de los recursos (p. ej., logiandes-dev)."
  type        = string
}

variable "region" {
  description = "Región de AWS (se usa para el nombre del servicio del endpoint de S3)."
  type        = string
}

variable "admin_cidr" {
  description = "Dirección IP pública del administrador en notación /32; única origen permitido para SSH al bastión."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.admin_cidr)) && endswith(var.admin_cidr, "/32")
    error_message = "admin_cidr debe ser una única dirección IPv4 en notación /32 (nunca 0.0.0.0/0)."
  }
}

variable "cidr" {
  description = "Bloque CIDR de la VPC."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.cidr))
    error_message = "cidr debe ser un bloque CIDR IPv4 válido."
  }
}

variable "zonas" {
  description = "Zonas de disponibilidad (misma región). La posición en la lista define el tercer octeto de cada subred: zona 0 -> .1/.11/.21, zona 1 -> .2/.12/.22."
  type        = list(string)

  validation {
    condition     = length(var.zonas) >= 2 && length(distinct(var.zonas)) == length(var.zonas)
    error_message = "Se requieren al menos dos zonas distintas para eliminar el punto único de falla del cómputo."
  }
}

variable "puerto_app" {
  description = "Puerto TCP en el que escuchan los nodos de aplicación (balanceador -> nodos)."
  type        = number
  default     = 8080
}

variable "puerto_datos" {
  description = "Puerto TCP reservado para PostgreSQL en la subred de datos (Tarea 3)."
  type        = number
  default     = 5432
}

variable "etiquetas" {
  description = "Etiquetas comunes adicionales."
  type        = map(string)
  default     = {}
}
