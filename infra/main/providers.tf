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
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_name, "--region", var.region]
    }
  }
}
