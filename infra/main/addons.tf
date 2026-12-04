# Add-ons de Kubernetes instalados con Helm. Permisos de AWS con EKS Pod Identity
# (más simple que IRSA: no hay que anotar ServiceAccounts ni gestionar el proveedor OIDC del clúster).

locals {
  lbc_sa = "aws-load-balancer-controller"
  eso_sa = "external-secrets"
  eso_ns = "external-secrets"
}

# ---------- AWS Load Balancer Controller ----------
module "lbc_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name                            = "${var.nombre}-aws-lbc"
  attach_aws_lb_controller_policy = true

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "kube-system"
      service_account = local.lbc_sa
    }
  }
}

resource "helm_release" "aws_lbc" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "3.7.1"
  namespace  = "kube-system"

  set = [
    { name = "clusterName", value = module.eks.cluster_name },
    # Con IMDSv2 (hop limit 1) el pod no puede leer la región/VPC de la instancia: se pasan explícitas
    { name = "region", value = var.region },
    { name = "vpcId", value = module.vpc.vpc_id },
    { name = "serviceAccount.name", value = local.lbc_sa },
    { name = "replicaCount", value = "1" }, # t3.small admite pocos pods por nodo
  ]

  depends_on = [module.lbc_pod_identity, module.eks]
}

# ---------- External Secrets Operator ----------
module "eso_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name                                  = "${var.nombre}-eso"
  attach_external_secrets_policy        = true
  external_secrets_secrets_manager_arns = [aws_db_instance.postgres.master_user_secret[0].secret_arn]
  external_secrets_create_permission    = false

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = local.eso_ns
      service_account = local.eso_sa
    }
  }
}

resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = "2.15.0"
  namespace        = local.eso_ns
  create_namespace = true

  set = [
    { name = "installCRDs", value = "true" },
    { name = "serviceAccount.name", value = local.eso_sa },
    # Solo el controlador (1 pod): la API v1 no necesita webhook de conversión
    { name = "webhook.create", value = "false" },
    { name = "certController.create", value = "false" },
  ]

  depends_on = [module.eso_pod_identity, module.eks]
}

# ClusterSecretStore (chart local): se instala después de que existan los CRDs de ESO
resource "helm_release" "cluster_secret_store" {
  name      = "cluster-secret-store"
  chart     = "${path.module}/charts/cluster-secret-store"
  namespace = local.eso_ns

  set = [{ name = "region", value = var.region }]

  depends_on = [helm_release.external_secrets]
}

# ---------- metrics-server (necesario para el HPA) ----------
resource "helm_release" "metrics_server" {
  name       = "metrics-server"
  repository = "https://kubernetes-sigs.github.io/metrics-server"
  chart      = "metrics-server"
  version    = "3.14.0"
  namespace  = "kube-system"

  depends_on = [module.eks]
}
