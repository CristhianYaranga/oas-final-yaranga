variable "region" {
  description = "Región de AWS"
  type        = string
  default     = "us-east-1"
}

variable "nombre" {
  description = "Prefijo de los recursos"
  type        = string
  default     = "precumbre"
}

variable "alumno" {
  description = "Valor de la etiqueta Alumno"
  type        = string
  default     = "yaranga-cristhian"
}

variable "node_instance_type" {
  description = "Tipo de instancia de los nodos de EKS (t3.small o c7i-flex.large)"
  type        = string
  default     = "t3.small"
}

variable "kubernetes_version" {
  description = "Versión de Kubernetes de EKS. null = la versión por defecto de EKS (soporte estándar)"
  type        = string
  default     = null
}

variable "admin_principal_arn" {
  description = "ARN del usuario/rol IAM que administra el clúster (el que ejecuta terraform y kubectl)"
  type        = string
}

variable "github_repo" {
  description = "Repositorio de GitHub autorizado para el CI/CD, formato owner/repo"
  type        = string
}

variable "alert_email" {
  description = "Correo que recibe las alarmas de CloudWatch y del presupuesto"
  type        = string
}

variable "alb_ready" {
  description = "true cuando el Ingress ya creó el ALB 'precumbre-alb': agrega el origen /api/* en CloudFront y la alarma 5XX"
  type        = bool
  default     = false
}

variable "alb_name" {
  description = "Nombre del ALB que crea el AWS Load Balancer Controller (anotación load-balancer-name)"
  type        = string
  default     = "precumbre-alb"
}

variable "budget_limit_usd" {
  description = "Límite mensual del AWS Budget en USD"
  type        = string
  default     = "10"
}
