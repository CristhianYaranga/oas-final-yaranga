# Clúster EKS con node group administrado (2 nodos) en subredes privadas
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

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  addons = {
    vpc-cni                = { before_compute = true }
    eks-pod-identity-agent = { before_compute = true }
    kube-proxy             = {}
    coredns                = {}
  }

  eks_managed_node_groups = {
    general = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = [var.node_instance_type]
      min_size       = 2
      max_size       = 3
      desired_size   = 2
    }
  }

  # Acceso con access entries (sin aws-auth ConfigMap)
  enable_cluster_creator_admin_permissions = false
  access_entries = {
    admin = {
      principal_arn = var.admin_principal_arn
      policy_associations = {
        admin = {
          policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
    # GitHub Actions: solo puede editar recursos del namespace de la app
    github_actions = {
      principal_arn = aws_iam_role.github_actions.arn
      policy_associations = {
        edit = {
          policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"
          access_scope = {
            type       = "namespace"
            namespaces = ["precumbre"]
          }
        }
      }
    }
  }
}
