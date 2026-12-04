#!/usr/bin/env bash
# Destruye TODO en AWS y verifica que no quede nada que cobre.
#   1) kubectl delete -k k8s/overlays/eks y espera a que el ALB y sus target groups desaparezcan
#      (si no, la VPC no se puede borrar y el destroy se queda colgado)
#   2) terraform destroy
#   3) verifica con AWS CLI: ALB, NAT, EIP, EBS, snapshots RDS, CloudFront, EKS y ENIs huérfanas
# Uso: scripts/down.sh            -> destruye infra/main (deja el bucket del estado, cuesta céntimos)
#      scripts/down.sh --todo     -> además destruye el bucket del estado (infra/bootstrap)
set -euo pipefail
source "$(dirname "$0")/comun.sh"
INICIO=$SECONDS
TODO=false
[[ "${1:-}" == "--todo" ]] && TODO=true

requiere aws terraform kubectl
verificar_credenciales
warn "Se DESTRUIRÁ toda la infraestructura de PreU Cumbre en $REGION (datos de RDS incluidos)."
confirmar "¿Destruir todo?"

tf_init_main
CLUSTER="$(tf_out cluster_name 2>/dev/null || echo precumbre-eks)"
VPC_ID="$(tf_out vpc_id 2>/dev/null || true)"

# ---------- 1) Borrar recursos de Kubernetes (el LBC elimina el ALB) ----------
paso "1/3 Eliminando la aplicación de EKS (Ingress -> ALB)"
if aws eks describe-cluster --name "$CLUSTER" >/dev/null 2>&1; then
  aws eks update-kubeconfig --name "$CLUSTER" --region "$REGION" >/dev/null
  if [[ -f "$RAIZ/k8s/overlays/eks/params.env" ]]; then
    kubectl delete -k "$RAIZ/k8s/overlays/eks" --ignore-not-found --wait=true --timeout=300s || true
  else
    kubectl -n "$NAMESPACE" delete ingress --all --wait=true --timeout=300s || true
    kubectl delete namespace "$NAMESPACE" --ignore-not-found --wait=true --timeout=300s || true
  fi
else
  warn "El clúster $CLUSTER no existe; se omite kubectl delete"
fi

paso "Esperando a que desaparezca el ALB '$ALB_NAME'"
for _ in $(seq 1 36); do
  [[ -z "$(estado_alb)" ]] && break
  sleep 10
done
if [[ -n "$(estado_alb)" ]]; then
  warn "El ALB sigue existiendo: se borra con AWS CLI"
  aws elbv2 delete-load-balancer --load-balancer-arn \
    "$(aws elbv2 describe-load-balancers --names "$ALB_NAME" --query 'LoadBalancers[0].LoadBalancerArn' --output text)"
  sleep 20
fi
ok "ALB eliminado"

target_groups() {
  aws resourcegroupstaggingapi get-resources --resource-type-filters elasticloadbalancing:targetgroup \
    --tag-filters "Key=elbv2.k8s.aws/cluster,Values=$CLUSTER" \
    --query 'ResourceTagMappingList[].ResourceARN' --output text 2>/dev/null || true
}
paso "Esperando a que desaparezcan los target groups del controlador"
for _ in $(seq 1 18); do
  [[ -z "$(target_groups)" ]] && break
  sleep 10
done
for tg in $(target_groups); do
  warn "Borrando target group huérfano $tg"
  aws elbv2 delete-target-group --target-group-arn "$tg" || true
done
ok "Target groups eliminados"

# ---------- 2) terraform destroy ----------
paso "2/3 terraform destroy (~15-20 min; con CloudFront, 5-10 min más)"
terraform -chdir="$TF_MAIN" destroy -input=false -auto-approve -var=alb_ready=false

if $TODO; then
  paso "Destruyendo el bucket del estado remoto (infra/bootstrap)"
  terraform -chdir="$TF_BOOT" destroy -input=false -auto-approve
fi

# ---------- 3) Verificación ----------
paso "3/3 Verificando que no queden recursos con costo"
PENDIENTES=0
revisar() {  # revisar "descripción" "salida del comando"
  local desc="$1" salida="$2"
  if [[ -z "$salida" || "$salida" == "None" ]]; then
    ok "$desc: ninguno"
  else
    printf '\033[1;31m  ✖ %s:\033[0m %s\n' "$desc" "$salida"
    PENDIENTES=$((PENDIENTES + 1))
  fi
}

revisar "Clúster EKS" "$(aws eks list-clusters --query "clusters[?@=='$CLUSTER']" --output text)"
revisar "Load balancers (ALB)" "$(aws elbv2 describe-load-balancers --query "LoadBalancers[?LoadBalancerName=='$ALB_NAME'].LoadBalancerArn" --output text 2>/dev/null)"
revisar "NAT Gateways" "$(aws ec2 describe-nat-gateways --filter Name=tag:Proyecto,Values=AP10 Name=state,Values=pending,available,deleting --query 'NatGateways[].NatGatewayId' --output text)"
revisar "Elastic IPs del proyecto" "$(aws ec2 describe-addresses --filters Name=tag:Proyecto,Values=AP10 --query 'Addresses[].PublicIp' --output text)"
revisar "Volúmenes EBS sin usar" "$(aws ec2 describe-volumes --filters Name=status,Values=available,creating --query 'Volumes[].VolumeId' --output text)"
revisar "Instancias EC2 del clúster" "$(aws ec2 describe-instances --filters "Name=tag:eks:cluster-name,Values=$CLUSTER" Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text)"
revisar "Instancias RDS" "$(aws rds describe-db-instances --query "DBInstances[?DBInstanceIdentifier=='precumbre-db'].DBInstanceStatus" --output text)"
revisar "Snapshots RDS" "$(aws rds describe-db-snapshots --db-instance-identifier precumbre-db --query 'DBSnapshots[].DBSnapshotIdentifier' --output text 2>/dev/null)"
# (el Learner Lab niega cloudfront:List*: en ese caso no hay distribuciones que revisar)
revisar "Distribuciones CloudFront" "$(aws cloudfront list-distributions --query "DistributionList.Items[?Comment=='PreU Cumbre - frontend + API'].Id" --output text 2>/dev/null)"
if [[ -n "$VPC_ID" ]]; then
  revisar "ENIs huérfanas en $VPC_ID" "$(aws ec2 describe-network-interfaces --filters Name=vpc-id,Values="$VPC_ID" --query 'NetworkInterfaces[].NetworkInterfaceId' --output text 2>/dev/null)"
fi
revisar "VPC del proyecto" "$(aws ec2 describe-vpcs --filters Name=tag:Proyecto,Values=AP10 --query 'Vpcs[].VpcId' --output text)"

rm -f "$RAIZ/k8s/overlays/eks/params.env"
TOTAL=$(( SECONDS - INICIO ))
echo
if (( PENDIENTES == 0 )); then
  printf '\033[1;32m✔ Todo destruido en %d min %d s. Revisa la consola de AWS (Billing) para la evidencia.\033[0m\n' $((TOTAL / 60)) $((TOTAL % 60))
else
  printf '\033[1;31m✖ Quedan %d tipo(s) de recursos: revísalos en la consola y bórralos a mano.\033[0m\n' "$PENDIENTES"
  exit 1
fi
