output "cloudfront_url" {
  description = "URL pública de la aplicación (frontend + /api/*)"
  value       = "https://${aws_cloudfront_distribution.cdn.domain_name}"
}

output "cloudfront_distribution_id" {
  value = aws_cloudfront_distribution.cdn.id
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
