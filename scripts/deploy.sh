#!/usr/bin/env bash
# Despliega la aplicación en EKS (la infraestructura ya debe existir):
#   1) genera k8s/overlays/eks/params.env con los outputs de Terraform
#   2) construye y sube a ECR las 4 imágenes (3 servicios + frontend) con la etiqueta $VERSION_INICIAL
#      (si ya existen se reutilizan: ECR es inmutable)
#   3) kubectl apply -k k8s/overlays/eks y espera los rollouts
# Uso: scripts/deploy.sh            (lo llama up.sh)
set -euo pipefail
source "$(dirname "$0")/comun.sh"

requiere aws terraform kubectl docker
verificar_credenciales
[[ -f "$TF_MAIN/backend.hcl" ]] || tf_init_main
kubeconfig

REGISTRY="$(tf_out ecr_registry)"

paso "Generando params.env del overlay eks"
cat > "$RAIZ/k8s/overlays/eks/params.env" <<EOF
ECR_REGISTRY=$REGISTRY
DB_HOST=$(tf_out rds_endpoint)
RDS_SECRET_ARN=$(tf_out rds_secret_arn)
EOF
ok "params.env listo"

paso "Login en ECR ($REGISTRY)"
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY" >/dev/null
ok "docker login correcto"

paso "Build y push de imágenes $VERSION_INICIAL (3 servicios + frontend)"
for s in "${IMAGENES[@]}"; do
  repo="precumbre/$s"
  if aws ecr describe-images --repository-name "$repo" --image-ids imageTag="$VERSION_INICIAL" >/dev/null 2>&1; then
    ok "$repo:$VERSION_INICIAL ya existe en ECR (etiquetas inmutables), se reutiliza"
    continue
  fi
  docker build --platform linux/amd64 --build-arg APP_VERSION="$VERSION_INICIAL" \
    -t "$REGISTRY/$repo:$VERSION_INICIAL" "$(contexto_build "$s")"
  docker push "$REGISTRY/$repo:$VERSION_INICIAL"
  ok "$repo:$VERSION_INICIAL subida"
done

paso "Aplicando k8s/overlays/eks"
kubectl apply -k "$RAIZ/k8s/overlays/eks"

paso "Esperando a que External Secrets cree el Secret db-credentials"
for _ in $(seq 1 30); do
  kubectl -n "$NAMESPACE" get secret db-credentials >/dev/null 2>&1 && break
  sleep 5
done
kubectl -n "$NAMESPACE" get secret db-credentials >/dev/null || {
  kubectl -n "$NAMESPACE" describe externalsecret db-credentials | tail -20
  fallo "No se creó db-credentials: revisa el ExternalSecret y el ClusterSecretStore"
}
ok "Secret db-credentials creado desde Secrets Manager"

paso "Esperando los rollouts"
for s in "${IMAGENES[@]}"; do
  kubectl -n "$NAMESPACE" rollout status "deployment/$s" --timeout=300s
done
kubectl -n "$NAMESPACE" get pods -o wide
