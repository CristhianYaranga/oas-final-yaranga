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

bucket_estado() { echo "precumbre-tfstate-$(aws sts get-caller-identity --query Account --output text)"; }

# Crea (idempotente) el bucket del estado remoto con AWS CLI: versionado, AES256 y sin acceso público.
# En el Learner Lab NO se usa Terraform para esto: el provider aws lee la configuración de Object Lock
# de todo aws_s3_bucket y el SCP del lab niega s3:GetBucketObjectLockConfiguration.
# (infra/bootstrap/main.tf queda como la versión Terraform equivalente para una cuenta propia.)
crear_bucket_estado() {
  local b; b="$(bucket_estado)"
  if aws s3api head-bucket --bucket "$b" >/dev/null 2>&1; then
    ok "El bucket s3://$b ya existe"
  else
    if [[ "$REGION" == "us-east-1" ]]; then
      aws s3api create-bucket --bucket "$b" >/dev/null
    else
      aws s3api create-bucket --bucket "$b" --create-bucket-configuration "LocationConstraint=$REGION" >/dev/null
    fi
    ok "Bucket s3://$b creado"
  fi
  aws s3api put-bucket-versioning --bucket "$b" --versioning-configuration Status=Enabled
  aws s3api put-bucket-encryption --bucket "$b" \
    --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
  aws s3api put-public-access-block --bucket "$b" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws s3api put-bucket-tagging --bucket "$b" \
    --tagging 'TagSet=[{Key=Proyecto,Value=AP10},{Key=Alumno,Value=yaranga-cristhian}]'
  ok "Versionado, cifrado AES256 y bloqueo de acceso público aplicados"
}

# Vacía (todas las versiones) y borra el bucket del estado
borrar_bucket_estado() {
  local b; b="$(bucket_estado)"
  aws s3api head-bucket --bucket "$b" >/dev/null 2>&1 || { ok "El bucket s3://$b no existe"; return; }
  python3 - "$b" <<'EOPY'
import json, subprocess, sys
b = sys.argv[1]
while True:
    r = json.loads(subprocess.check_output(["aws", "s3api", "list-object-versions", "--bucket", b, "--max-items", "500", "--output", "json"]) or b"{}")
    objs = [{"Key": o["Key"], "VersionId": o["VersionId"]} for k in ("Versions", "DeleteMarkers") for o in (r.get(k) or [])]
    if not objs:
        break
    subprocess.check_call(["aws", "s3api", "delete-objects", "--bucket", b, "--delete", json.dumps({"Objects": objs, "Quiet": True})])
EOPY
  aws s3api delete-bucket --bucket "$b"
  ok "Bucket s3://$b borrado"
}

tf_init_main() {
  local bucket
  bucket="$(bucket_estado)"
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
