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

variable "enable_budget" {
  description = "Crear el AWS Budget mensual (el Learner Lab de AWS Academy no lo permite: false)"
  type        = bool
  default     = false
}

variable "rds_managed_password" {
  description = "true: RDS gestiona la contraseña en Secrets Manager. false: la genera Terraform (alternativa si el lab lo bloquea)"
  type        = bool
  default     = true
}

variable "enable_cloudfront" {
  description = "true: frontend en S3 + CloudFront (OAC) con /api/* al ALB. false: frontend en EKS detrás del ALB (AWS Academy Learner Lab niega CloudFront)"
  type        = bool
  default     = false
}
