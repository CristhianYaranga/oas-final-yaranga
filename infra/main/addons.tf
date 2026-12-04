# Add-ons de Kubernetes instalados con Helm.
# Learner Lab: sin IRSA ni Pod Identity. Los pods usan las credenciales del NODO (LabRole)
# leídas por IMDSv2 (hop limit 2 en el launch template, ver eks.tf). Ninguna ServiceAccount lleva anotación de rol.

# ---------- AWS Load Balancer Controller ----------
resource "helm_release" "aws_lbc" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "3.7.1"
  namespace  = "kube-system"

  set = [
    { name = "clusterName", value = aws_eks_cluster.this.name },
    # Se pasan explícitas para no depender de que el pod descubra la región y la VPC
    { name = "region", value = var.region },
    { name = "vpcId", value = module.vpc.vpc_id },
    { name = "serviceAccount.name", value = "aws-load-balancer-controller" },
    { name = "replicaCount", value = "1" }, # t3.small admite pocos pods por nodo
  ]

  depends_on = [aws_eks_node_group.general]
}

# ---------- External Secrets Operator ----------
resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = "2.15.0"
  namespace        = "external-secrets"
  create_namespace = true

  set = [
    { name = "installCRDs", value = "true" },
    # Solo el controlador (1 pod): la API v1 no necesita webhook de conversión
    { name = "webhook.create", value = "false" },
    { name = "certController.create", value = "false" },
  ]

  depends_on = [aws_eks_node_group.general]
}

# ClusterSecretStore hacia Secrets Manager SIN bloque auth (usa LabRole del nodo).
# Chart local: se instala después de que existan los CRDs de ESO.
resource "helm_release" "cluster_secret_store" {
  name      = "cluster-secret-store"
  chart     = "${path.module}/charts/cluster-secret-store"
  namespace = "external-secrets"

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

  depends_on = [aws_eks_node_group.general]
}
