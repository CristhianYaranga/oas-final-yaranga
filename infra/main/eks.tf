# Clúster EKS con node group administrado (2 nodos) en subredes privadas.
# AWS Academy Learner Lab: no se pueden crear recursos IAM, así que el clúster y los nodos
# usan el rol existente "LabRole" (data source en iam.tf).
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.30"

  name               = "${var.nombre}-eks"
  kubernetes_version = var.kubernetes_version
  # Evita el cobro de "extended support" (6 veces más caro)
  upgrade_policy = { support_type = "STANDARD" }

  # Endpoint público para kubectl desde la laptop y desde GitHub Actions
  endpoint_public_access = true

  # Sin logs del plano de control (ahorro y evita log groups huérfanos tras el destroy)
  enabled_log_types           = []
  create_cloudwatch_log_group = false

  # --- Restricciones del Learner Lab: ningún recurso IAM ---
  create_iam_role   = false
  iam_role_arn      = data.aws_iam_role.lab.arn
  enable_irsa       = false # sin proveedor OIDC del clúster
  create_kms_key    = false # sin cifrado KMS de Secrets (necesitaría una política IAM)
  encryption_config = null

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  addons = {
    vpc-cni    = { before_compute = true }
    kube-proxy = {}
    coredns    = {}
  }

  eks_managed_node_groups = {
    general = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = [var.node_instance_type]
      min_size       = 2
      max_size       = 3
      desired_size   = 2

      create_iam_role = false
      iam_role_arn    = data.aws_iam_role.lab.arn

      # hop limit 2: los pods (AWS LB Controller, External Secrets) pueden leer IMDSv2
      # y usar las credenciales del nodo (LabRole), ya que no hay IRSA ni Pod Identity
      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 2
      }
    }
  }

  # Quien ejecuta Terraform (rol voclabs del lab) queda como administrador del clúster.
  # GitHub Actions usa las mismas credenciales temporales del lab, así que no necesita otro access entry.
  enable_cluster_creator_admin_permissions = true
}
