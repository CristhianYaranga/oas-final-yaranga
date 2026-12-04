terraform {
  required_version = ">= 1.10"

  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.75" }
    helm   = { source = "hashicorp/helm", version = "~> 3.3" }
    random = { source = "hashicorp/random", version = "~> 3.7" }
  }

  # Estado remoto en S3 (bucket creado por infra/bootstrap) con bloqueo nativo de S3.
  # Configuración parcial: terraform init -backend-config=backend.hcl (ver backend.hcl.example)
  backend "s3" {
    key          = "ap10/main.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
