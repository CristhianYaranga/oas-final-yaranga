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
IMAGENES=("${SERVICIOS[@]}" frontend)   # el frontend corre en EKS cuando no hay CloudFront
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

# ARN del rol que ejecuta los comandos (en el Learner Lab: assumed-role/voclabs/...),
# convertido al ARN del rol IAM para mostrarlo.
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
  # AWS Academy Learner Lab: todo usa el rol existente LabRole (no se pueden crear recursos IAM)
  aws iam get-role --role-name LabRole >/dev/null 2>&1 \
    || fallo "No existe el rol LabRole en esta cuenta (¿es la cuenta del Learner Lab?)."
  ok "LabRole disponible"
  warn "Las credenciales del Learner Lab caducan (~4 h): si algo falla con ExpiredToken, cópialas de nuevo a ~/.aws/credentials."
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

# Carpeta de build de cada imagen
contexto_build() {
  if [[ "$1" == "frontend" ]]; then echo "$RAIZ/frontend"; else echo "$RAIZ/services/$1"; fi
}

kubeconfig() {
  aws eks update-kubeconfig --name "$(tf_out cluster_name)" --region "$REGION" >/dev/null
  ok "kubeconfig apunta a $(kubectl config current-context)"
}

# Estado del ALB creado por el Ingress (vacío si no existe)
estado_alb() {
  aws elbv2 describe-load-balancers --names "$ALB_NAME" \
    --query 'LoadBalancers[0].State.Code' --output text 2>/dev/null || true
}
