# Bootstrap: crea el bucket S3 para el estado remoto de infra/main.
# NOTA Learner Lab: los scripts crean este bucket con AWS CLI (scripts/comun.sh, crear_bucket_estado),
# porque el provider aws lee la config. de Object Lock y el SCP del lab lo niega. Este stack sirve para una cuenta propia.
# Usa estado LOCAL (ignorado por git). Se ejecuta una sola vez:
#   terraform -chdir=infra/bootstrap init && terraform -chdir=infra/bootstrap apply
# No se destruye con scripts/down.sh (cuesta céntimos y guarda el historial del estado).

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.75" }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Proyecto = "AP10"
      Alumno   = "yaranga-cristhian"
    }
  }
}

variable "region" {
  type    = string
  default = "us-east-1"
}

data "aws_caller_identity" "actual" {}

# El nombre incluye el ID de cuenta para que sea único a nivel global
resource "aws_s3_bucket" "tfstate" {
  bucket        = "precumbre-tfstate-${data.aws_caller_identity.actual.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket                  = aws_s3_bucket.tfstate.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket" {
  value = aws_s3_bucket.tfstate.bucket
}
