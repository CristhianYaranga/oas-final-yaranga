output "app_url" {
  description = "URL pública de la aplicación: CloudFront (HTTPS) o, en el Learner Lab, el DNS del ALB (HTTP)"
  value = (var.enable_cloudfront ? "https://${aws_cloudfront_distribution.cdn[0].domain_name}" :
  var.alb_ready ? "http://${data.aws_lb.alb[0].dns_name}" : "(se conoce cuando alb_ready = true)")
}

output "cloudfront_distribution_id" {
  description = "Vacío si enable_cloudfront = false"
  value       = var.enable_cloudfront ? aws_cloudfront_distribution.cdn[0].id : ""
}

output "cluster_name" {
  value = aws_eks_cluster.this.name
}

output "ecr_registry" {
  description = "Registro de ECR (para params.env del overlay eks)"
  value       = "${data.aws_caller_identity.actual.account_id}.dkr.ecr.${var.region}.amazonaws.com"
}

output "ecr_urls" {
  value = { for k, r in aws_ecr_repository.svc : k => r.repository_url }
}

output "rds_endpoint" {
  value = aws_db_instance.postgres.address
}

output "rds_secret_arn" {
  description = "Secreto de Secrets Manager con usuario/contraseña de RDS (lo lee External Secrets)"
  value       = local.rds_secret_arn
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "lab_role_arn" {
  description = "Rol del Learner Lab usado por el clúster y los nodos"
  value       = data.aws_iam_role.lab.arn
}
