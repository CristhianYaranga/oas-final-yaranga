#!/usr/bin/env bash
# Levanta TODO en AWS, de punta a punta (unos 25-35 minutos). En el Learner Lab (enable_cloudfront = false)
# la aplicación queda en http://<DNS del ALB>; con CloudFront, en https://<id>.cloudfront.net.
#   bootstrap del estado -> terraform apply (alb_ready=false) -> kubeconfig -> imágenes v1.0.0 en ECR
#   -> kubectl apply -k k8s/overlays/eks -> espera el ALB -> terraform apply (alb_ready=true) -> URL de la aplicación
# Requisitos: aws configure hecho, infra/main/terraform.tfvars completo, Docker encendido.
set -euo pipefail
source "$(dirname "$0")/comun.sh"
INICIO=$SECONDS

requiere aws terraform kubectl docker
verificar_credenciales
docker info >/dev/null 2>&1 || fallo "Docker no está encendido."

warn "Esto CREA recursos con costo en AWS (EKS, NAT, RDS, ALB): ~0.25 USD/hora de créditos del lab."
confirmar "¿Levantar la infraestructura de PreU Cumbre en $REGION?"

paso "1/7 Bootstrap: bucket S3 del estado remoto"
terraform -chdir="$TF_BOOT" init -input=false >/dev/null
terraform -chdir="$TF_BOOT" apply -input=false -auto-approve
tf_init_main

paso "2/7 terraform apply (alb_ready=false): VPC, EKS, RDS, ECR, S3, CloudFront, add-ons"
terraform -chdir="$TF_MAIN" apply -input=false -auto-approve -var=alb_ready=false
ok "Infraestructura base lista ($(( (SECONDS - INICIO) / 60 )) min)"

paso "3/7 kubeconfig"
kubeconfig
kubectl get nodes -o wide

paso "4-5/7 Imágenes en ECR y despliegue en EKS"
"$RAIZ/scripts/deploy.sh"

paso "6/7 Esperando a que el AWS Load Balancer Controller cree el ALB '$ALB_NAME'"
for i in $(seq 1 60); do
  estado="$(estado_alb)"
  [[ "$estado" == "active" ]] && break
  printf '  estado ALB: %s (%ds)\r' "${estado:-no existe aún}" $((i * 10))
  sleep 10
done
[[ "$(estado_alb)" == "active" ]] || {
  kubectl -n "$NAMESPACE" describe ingress precumbre | tail -20
  fallo "El ALB no llegó a 'active' en 10 minutos"
}
echo
ok "ALB activo: $(aws elbv2 describe-load-balancers --names "$ALB_NAME" --query 'LoadBalancers[0].DNSName' --output text)"
kubectl -n "$NAMESPACE" get ingress

paso "7/7 terraform apply (alb_ready=true): alarma 5XX (+ origen /api/* si hay CloudFront)"
terraform -chdir="$TF_MAIN" apply -input=false -auto-approve -var=alb_ready=true

CF_ID="$(tf_out cloudfront_distribution_id)"
if [[ -n "$CF_ID" ]]; then
  paso "Esperando a que CloudFront propague la configuración (puede tardar unos minutos)"
  aws cloudfront wait distribution-deployed --id "$CF_ID"
fi

URL="$(tf_out app_url)"
paso "Prueba rápida"
for s in alumnos cursos matriculas; do
  printf '  %-11s ' "$s"; curl -s --max-time 10 "$URL/api/$s/health" || echo "(sin respuesta aún)"; echo
done
printf '  %-11s ' "frontend"; curl -s -o /dev/null -w 'HTTP %{http_code}\n' --max-time 10 "$URL/" || echo "(sin respuesta aún)"

TOTAL=$(( SECONDS - INICIO ))
printf '\n\033[1;32m================ LISTO ================\033[0m\n'
echo "  Aplicación:        $URL"
echo "  Tiempo total:      $((TOTAL / 60)) min $((TOTAL % 60)) s"
echo "  Recuerda: confirma la suscripción SNS en tu correo y apaga todo con scripts/down.sh"
echo "  CI/CD (Learner Lab, sin OIDC): carga las credenciales temporales en GitHub con"
echo "    gh secret set AWS_ACCESS_KEY_ID     --body \"\$(aws configure get aws_access_key_id)\""
echo "    gh secret set AWS_SECRET_ACCESS_KEY --body \"\$(aws configure get aws_secret_access_key)\""
echo "    gh secret set AWS_SESSION_TOKEN     --body \"\$(aws configure get aws_session_token)\""
