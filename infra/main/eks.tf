# Clúster EKS con node group administrado (2 nodos) en subredes privadas.
#
# AWS Academy Learner Lab: no se pueden crear recursos IAM y el rol voclabs tiene DENEGADO iam:GetRole
# sobre sí mismo. El módulo terraform-aws-modules/eks siempre ejecuta data "aws_iam_session_context"
# (que hace iam:GetRole), por eso aquí se usan los recursos aws_eks_* directamente:
#   - clúster y nodos con el rol existente LabRole (data source en iam.tf)
#   - quien crea el clúster (voclabs) queda como admin con bootstrap_cluster_creator_admin_permissions
#   - vpc-cni, kube-proxy y coredns los instala EKS por defecto (add-ons autogestionados)

resource "aws_eks_cluster" "this" {
  name     = "${var.nombre}-eks"
  version  = var.kubernetes_version # null = versión por defecto de EKS
  role_arn = data.aws_iam_role.lab.arn

  vpc_config {
    subnet_ids              = module.vpc.private_subnets
    endpoint_public_access  = true # kubectl desde la laptop y desde GitHub Actions
    endpoint_private_access = true # los nodos hablan con el API server dentro de la VPC
  }

  access_config {
    authentication_mode                         = "API_AND_CONFIG_MAP"
    bootstrap_cluster_creator_admin_permissions = true
  }

  # Evita el cobro de "extended support" (6 veces más caro)
  upgrade_policy {
    support_type = "STANDARD"
  }

  # Sin logs del plano de control (ahorro) y sin cifrado KMS de Secrets (necesitaría IAM)
  enabled_cluster_log_types = []
}

# Launch template de los nodos: IMDSv2 con hop limit 2 para que los pods (AWS LB Controller,
# External Secrets) usen las credenciales del nodo (LabRole), ya que no hay IRSA ni Pod Identity.
# Sin security groups propios: EKS adjunta el security group del clúster a los nodos.
resource "aws_launch_template" "nodos" {
  name_prefix = "${var.nombre}-nodos-"

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  # default_tags no llega a las instancias que lanza el node group: se etiquetan aquí
  tag_specifications {
    resource_type = "instance"
    tags = {
      Name     = "${var.nombre}-eks-nodo"
      Proyecto = "AP10"
      Alumno   = var.alumno
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Proyecto = "AP10"
      Alumno   = var.alumno
    }
  }
}

resource "aws_eks_node_group" "general" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = "general"
  node_role_arn   = data.aws_iam_role.lab.arn
  subnet_ids      = module.vpc.private_subnets

  ami_type       = "AL2023_x86_64_STANDARD"
  instance_types = [var.node_instance_type]
  capacity_type  = "ON_DEMAND"

  scaling_config {
    min_size     = 2
    desired_size = 2
    max_size     = 3
  }

  update_config {
    max_unavailable = 1
  }

  launch_template {
    id      = aws_launch_template.nodos.id
    version = aws_launch_template.nodos.latest_version
  }
}
