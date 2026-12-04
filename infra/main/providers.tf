provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Proyecto = "AP10"
      Alumno   = var.alumno
    }
  }
}

# Helm se conecta al clúster EKS con un token temporal de "aws eks get-token"
provider "helm" {
  kubernetes = {
    host                   = aws_eks_cluster.this.endpoint
    cluster_ca_certificate = base64decode(aws_eks_cluster.this.certificate_authority[0].data)
    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", aws_eks_cluster.this.name, "--region", var.region]
    }
  }
}
