# oas-final-yaranga · PreU Cumbre

Proyecto final **S13 · AP10** del curso OAS (Orquestadores y Automatización de Software).
**Alumno:** Cristhian Yaranga Julian

Sistema de matrículas para la academia preuniversitaria **PreU Cumbre**, desplegado en AWS con una arquitectura de microservicios (EKS + RDS PostgreSQL + CloudFront). El caso completo está en [`docs/caso.md`](docs/caso.md).

## Estructura

```
services/        # alumnos-svc, cursos-svc, matriculas-svc (FastAPI)
frontend/        # SPA vanilla (HTML + CSS + JS)
docker-compose.yml
infra/bootstrap  # bucket S3 del estado remoto de Terraform
infra/main       # VPC, EKS, RDS, ECR, CloudFront, monitoreo, OIDC
k8s/             # kustomize: base + overlays kind / eks
loadtest/        # k6
scripts/         # up.sh, deploy.sh, down.sh
docs/            # caso, costos, ADR, arquitectura
```

> README en construcción: se completa en la Fase 7.
