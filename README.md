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


## CI/CD con GitHub Actions

El workflow [`.github/workflows/deploy-matriculas.yml`](.github/workflows/deploy-matriculas.yml) se ejecuta en cada **push a `main` que cambie `services/matriculas-svc/**`**, y también a mano desde *Actions → deploy-matriculas → Run workflow*. Hace lo siguiente:

1. **test**: ejecuta `pytest` en matriculas-svc.
2. **deploy**: obtiene credenciales de AWS por **OIDC** (sin llaves), hace login en ECR, construye y sube `precumbre/matriculas-svc:v1.0.<run_number>` (el build-arg `APP_VERSION` toma el mismo valor), y luego ejecuta `kubectl set image` y `kubectl rollout status` en EKS.

El rol IAM (`output github_role_arn`) solo lo puede asumir `repo:<github_repo>:ref:refs/heads/main`. Tiene permisos para hacer push a los repos de ECR y `eks:DescribeCluster`. Dentro del clúster, su access entry le da `AmazonEKSEditPolicy` **solo en el namespace `precumbre`**.

### 1. Crear el repositorio en GitHub y hacer el push inicial

```bash
# Con GitHub CLI (yay -S github-cli; gh auth login):
gh repo create oas-final-yaranga --public --source=. --remote=origin --push

# O a mano: crea el repo vacío "oas-final-yaranga" en github.com (sin README) y luego:
git remote add origin git@github.com:<tu-usuario>/oas-final-yaranga.git
git push -u origin main
```

> En `infra/main/terraform.tfvars`, `github_repo` debe ser exactamente `<tu-usuario>/oas-final-yaranga`. Si no coincide, AWS rechaza el OIDC con `Not authorized to perform sts:AssumeRoleWithWebIdentity`.

### 2. Configurar la variable `AWS_ROLE_ARN`

Cuando `scripts/up.sh` termine:

```bash
terraform -chdir=infra/main output -raw github_role_arn
# Con gh:
gh variable set AWS_ROLE_ARN --body "$(terraform -chdir=infra/main output -raw github_role_arn)"
```

O en la web: *Settings → Secrets and variables → Actions → pestaña **Variables** → New repository variable* → `AWS_ROLE_ARN` = el ARN. Es una **variable**, no un secret, porque un ARN no es información sensible. `AWS_REGION` (por defecto `us-east-1`) y `EKS_CLUSTER` (por defecto `precumbre-eks`) son opcionales.

### 3. Hacer el "cambio visible" (demostración)

1. Antes del cambio, revisa el pie de la página en CloudFront (`matriculas v1.0.0`) y ejecuta `curl https://<cloudfront>/api/matriculas/health`.
2. Cambia el mensaje en `services/matriculas-svc/app/main.py`:
   ```python
   MENSAJE_MATRICULA = "¡Matrícula confirmada! Nos vemos en clase - PreU Cumbre v2"
   ```
3. `git commit -am "matriculas: nuevo mensaje de confirmación" && git push`
4. En *Actions* verás el pipeline (test, luego deploy). En la terminal puedes seguir el rollout con `kubectl -n precumbre get pods -w`.
5. Al terminar, el pie de página muestra `matriculas v1.0.<N>` y al matricular aparece el nuevo mensaje. Comprueba la versión con `curl .../api/matriculas/health`.

> Si vuelves a ejecutar `scripts/deploy.sh`, matriculas-svc regresa a `v1.0.0`, que es la versión del overlay. Las demás imágenes de ECR siguen disponibles.
