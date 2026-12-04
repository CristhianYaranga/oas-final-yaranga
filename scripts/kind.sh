#!/usr/bin/env bash
# Entorno Kubernetes LOCAL con kind (sin costo). Uso:
#   scripts/kind.sh up     -> crea el clúster, instala ingress-nginx + metrics-server, construye/carga imágenes y aplica
#   scripts/kind.sh down   -> borra el clúster
# Ingress en http://localhost:8081
set -euo pipefail

CLUSTER=precumbre
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
INGRESS_NGINX_VERSION=controller-v1.15.1
SERVICIOS=(alumnos-svc cursos-svc matriculas-svc)

paso() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

up() {
  if ! grep -qx "$CLUSTER" <<<"$(kind get clusters 2>/dev/null)"; then
    paso "Creando clúster kind '$CLUSTER'"
    kind create cluster --name "$CLUSTER" --config "$RAIZ/k8s/overlays/kind/kind-config.yaml"
  fi
  kubectl config use-context "kind-$CLUSTER"

  paso "Instalando ingress-nginx ($INGRESS_NGINX_VERSION)"
  kubectl apply -f "https://raw.githubusercontent.com/kubernetes/ingress-nginx/$INGRESS_NGINX_VERSION/deploy/static/provider/kind/deploy.yaml"

  paso "Instalando metrics-server (con --kubelet-insecure-tls, necesario en kind)"
  kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
  kubectl -n kube-system patch deployment metrics-server --type=json \
    -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]' || true

  paso "Construyendo y cargando imágenes locales en kind"
  for s in "${SERVICIOS[@]}"; do
    docker build -q --build-arg APP_VERSION=v1.0.0-kind -t "precumbre/$s:local" "$RAIZ/services/$s"
    kind load docker-image "precumbre/$s:local" --name "$CLUSTER"
  done
  docker build -q -t precumbre/frontend:local "$RAIZ/frontend"
  kind load docker-image precumbre/frontend:local --name "$CLUSTER"

  paso "Esperando a ingress-nginx"
  kubectl -n ingress-nginx wait --for=condition=ready pod -l app.kubernetes.io/component=controller --timeout=180s

  paso "Aplicando k8s/overlays/kind"
  kubectl apply -k "$RAIZ/k8s/overlays/kind"
  kubectl -n precumbre rollout status deployment/postgres --timeout=180s
  for s in "${SERVICIOS[@]}" frontend; do
    kubectl -n precumbre rollout status "deployment/$s" --timeout=240s
  done

  paso "Listo: http://localhost:8081 (frontend) y http://localhost:8081/api/cursos"
  kubectl -n precumbre get all
}

down() {
  paso "Borrando clúster kind '$CLUSTER'"
  kind delete cluster --name "$CLUSTER"
}

case "${1:-up}" in
  up) up ;;
  down) down ;;
  *) echo "Uso: $0 [up|down]"; exit 1 ;;
esac
