#!/usr/bin/env bash
# Funciones y variables compartidas por up.sh, deploy.sh y down.sh (se carga con "source").

# shellcheck disable=SC2034  # variables usadas por los scripts que cargan este archivo
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_MAIN="$RAIZ/infra/main"
TF_BOOT="$RAIZ/infra/bootstrap"
REGION="${AWS_REGION:-us-east-1}"
export AWS_REGION="$REGION" AWS_DEFAULT_REGION="$REGION" AWS_PAGER=""
ALB_NAME="precumbre-alb"
NAMESPACE="precumbre"
SERVICIOS=(alumnos-svc cursos-svc matriculas-svc)
VERSION_INICIAL="${VERSION_INICIAL:-v1.0.0}"

paso() { printf '\n\033[1;34m==> [%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*"; }
ok()   { printf '\033[1;32m  ✔ %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m  ! %s\033[0m\n' "$*"; }
fallo() { printf '\033[1;31m  ✖ %s\033[0m\n' "$*" >&2; exit 1; }

requiere() {
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null || fallo "Falta '$cmd'. Instálalo antes de continuar (ver README)."
  done
}

confirmar() {
  local respuesta
  read -r -p "$1 Escribe 'si' para continuar: " respuesta
  [[ "$respuesta" == "si" ]] || fallo "Cancelado por el usuario."
}

# ARN del usuario/rol que ejecuta los comandos. Si es un rol asumido (SSO/STS),
# lo convierte al ARN del rol IAM, que es lo que aceptan las access entries de EKS.
principal_arn() {
  local arn
  arn="$(aws sts get-caller-identity --query Arn --output text)"
  if [[ "$arn" =~ ^arn:aws:sts::([0-9]+):assumed-role/([^/]+)/.+$ ]]; then
    echo "arn:aws:iam::${BASH_REMATCH[1]}:role/${BASH_REMATCH[2]}"
  else
    echo "$arn"
  fi
}

verificar_credenciales() {
  aws sts get-caller-identity >/dev/null 2>&1 || fallo "No hay credenciales de AWS válidas. Ejecuta 'aws configure'."
  [[ -f "$TF_MAIN/terraform.tfvars" ]] || fallo "Falta infra/main/terraform.tfvars (copia terraform.tfvars.example y complétalo)."
  ok "Cuenta AWS: $(aws sts get-caller-identity --query Account --output text) | Principal: $(principal_arn)"
}

# Variables que se pasan siempre a terraform (el admin del clúster = quien ejecuta el script)
tf_vars_comunes() {
  echo "-var=admin_principal_arn=$(principal_arn)"
}

tf_init_main() {
  local bucket
  bucket="$(terraform -chdir="$TF_BOOT" output -raw state_bucket 2>/dev/null || true)"
  if [[ -z "$bucket" ]]; then
    bucket="precumbre-tfstate-$(aws sts get-caller-identity --query Account --output text)"
  fi
  printf 'bucket = "%s"\n' "$bucket" > "$TF_MAIN/backend.hcl"
  terraform -chdir="$TF_MAIN" init -input=false -reconfigure -backend-config=backend.hcl >/dev/null
  ok "Terraform inicializado con backend s3://$bucket"
}

tf_out() { terraform -chdir="$TF_MAIN" output -raw "$1"; }

kubeconfig() {
  aws eks update-kubeconfig --name "$(tf_out cluster_name)" --region "$REGION" >/dev/null
  ok "kubeconfig apunta a $(kubectl config current-context)"
}

# Estado del ALB creado por el Ingress (vacío si no existe)
estado_alb() {
  aws elbv2 describe-load-balancers --names "$ALB_NAME" \
    --query 'LoadBalancers[0].State.Code' --output text 2>/dev/null || true
}
