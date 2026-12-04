# oas-final-yaranga · PreU Cumbre

Proyecto final **S13 · AP10** del curso OAS (Orquestadores y Automatización de Software).
**Alumno:** Cristhian Yaranga Julian · **Etiquetas AWS:** `Proyecto=AP10`, `Alumno=yaranga-cristhian`

**PreU Cumbre** es una academia preuniversitaria que prepara a postulantes para la UNI, San Marcos y otras universidades. Hoy maneja las matrículas en Excel y WhatsApp, así que sobrevende cupos y los alumnos no saben si quedan vacantes. Este repositorio contiene un sistema de matrículas con **3 microservicios** (alumnos, cursos y matrículas) y un frontend web, desplegados en **AWS** con EKS, RDS PostgreSQL, CloudFront, CI/CD por GitHub Actions y monitoreo con CloudWatch.

- Caso de negocio, casos de uso y tabla de microservicios: [`docs/caso.md`](docs/caso.md)
- Tabla de componentes (componente | servicio AWS | por qué): [`docs/componentes.md`](docs/componentes.md)
- Decisiones de arquitectura: [`docs/adr/`](docs/adr/)
- Control de costos: [`docs/costos.md`](docs/costos.md)

![Arquitectura](docs/arquitectura.png)

## 🎥 Video de la demostración

> Enlace: **_(pendiente)_**

## Arquitectura en breve

```
Usuarios ──HTTPS──▶ CloudFront ──/*──────▶ S3 (privado, OAC)            frontend estático
                         └──────/api/*──▶ ALB (Ingress) ──▶ EKS ─┬─ alumnos-svc   ─┐
                                                                 ├─ cursos-svc    ─┼─SQL─▶ RDS PostgreSQL
                                                                 └─ matriculas-svc─┘       (un esquema por servicio)
                                                                     (HPA 2-6) ──REST──▶ alumnos / cursos
GitHub Actions ──OIDC──▶ IAM ──▶ push a ECR ──▶ kubectl set image (EKS)
CloudWatch (CPU RDS, 5XX ALB) ──▶ SNS ──▶ correo · AWS Budget 10 USD
```

| Servicio | Responsabilidad | Endpoints |
|---|---|---|
| `alumnos-svc` | Registro de alumnos (DNI único) | `GET/POST /api/alumnos`, `GET /api/alumnos/{id}` |
| `cursos-svc` | Catálogo y control **atómico** de cupos | `GET/POST /api/cursos`, `GET /api/cursos/{id}`, `POST /api/cursos/{id}/reservar-cupo` · `liberar-cupo` (internos), `GET /api/cursos/test/error` (**solo para probar la alarma 5XX**) |
| `matriculas-svc` | Matricular y anular; llama a los otros dos por HTTP | `GET/POST /api/matriculas` (`?alumno_id=` para el historial), `GET /api/matriculas/{id}`, `POST /api/matriculas/{id}/anular` |

Todos responden `GET /health` y `GET /api/<svc>/health` con `{"status","service","version"}`. Las respuestas de error son: **404** cuando no existe, **409** para DNI duplicado, matrícula duplicada o *"Sin vacantes"*, **422** para datos inválidos y **503** cuando otro servicio no responde (timeout de 3 s).

**Configuración** (variables de entorno): `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`, `DB_SCHEMA`, `DB_SSLMODE`, `ALUMNOS_URL`, `CURSOS_URL`, `HTTP_TIMEOUT`, `APP_VERSION` y `SEED`. `APP_VERSION` se fija en la imagen con `--build-arg` y se muestra en `/health` y en el pie del frontend. `SEED=true` crea 4 cursos de ejemplo con pocos cupos, para demostrar el caso *"Sin vacantes"*.

**Esquemas de la base de datos:** cada servicio ejecuta `CREATE SCHEMA IF NOT EXISTS <su_esquema>` y crea solo sus tablas al arrancar, protegido con un advisory lock para que 2 réplicas no choquen. Elegí esto en lugar de un Job de Kubernetes porque es más simple, funciona igual en compose, en kind y en EKS, y no obliga a coordinar el orden de arranque ([ADR 0002](docs/adr/0002-rds-esquema-por-servicio.md)).

## Requisitos

| Herramienta | Para qué | Instalación (CachyOS / Arch) |
|---|---|---|
| Docker + Docker Compose | entorno local, build de imágenes y kind | `sudo pacman -S docker docker-compose` (o Docker Desktop) |
| kubectl, kind | Kubernetes local | `sudo pacman -S kubectl` · `yay -S kind-bin` |
| Terraform ≥ 1.10 | infraestructura | `yay -S terraform` |
| AWS CLI v2 | credenciales, ECR, EKS y scripts | `sudo pacman -S aws-cli-v2` |
| k6 (o hey) | prueba de carga | `yay -S k6-bin` · `yay -S hey-bin` (o con Docker: `grafana/k6`) |
| GitHub CLI (opcional) | crear el repo y configurar variables | `sudo pacman -S github-cli` |

## 1. Correr en local con Docker Compose

```bash
docker compose up -d --build        # postgres + 3 servicios + nginx (imita CloudFront + ALB)
docker compose ps                   # todos en (healthy)
xdg-open http://localhost:8080      # frontend
```

Para probar los casos de uso con curl:

```bash
B=http://localhost:8080; H='Content-Type: application/json'
curl -s -X POST $B/api/alumnos -H "$H" -d '{"nombres":"Lucía Ramos","dni":"72345678","carrera_objetivo":"Ing. de Sistemas – UNI"}'   # CU1
curl -s $B/api/cursos                                                                                                         # CU2 (vacantes)
curl -s -X POST $B/api/matriculas -H "$H" -d '{"alumno_id":1,"curso_id":4}'      # CU3: pasa por los 3 servicios
curl -s -X POST $B/api/matriculas -H "$H" -d '{"alumno_id":1,"curso_id":4}'      # 409: ya matriculado
curl -s -X POST $B/api/alumnos -H "$H" -d '{"nombres":"Diego Flores","dni":"71112223"}'
curl -s -X POST $B/api/matriculas -H "$H" -d '{"alumno_id":2,"curso_id":4}'      # CU5: 409 "Sin vacantes" (curso de 1 cupo)
curl -s -X POST $B/api/matriculas/1/anular                                        # CU4: libera el cupo
curl -s "$B/api/matriculas?alumno_id=1"                                           # CU4: historial
docker compose down -v
```

Tests unitarios (no necesitan base de datos): `cd services/<svc> && pip install -r requirements-dev.txt && python -m pytest -q`

## 2. Correr en Kubernetes local (kind)

```bash
scripts/kind.sh up      # clúster + ingress-nginx + metrics-server + imágenes locales + kubectl apply -k k8s/overlays/kind
kubectl -n precumbre get all
curl -s localhost:8081/api/cursos
scripts/kind.sh down
```

El overlay `kind` incluye un Postgres dentro del clúster, un Secret `db-credentials` **de prueba** y el Ingress con `ingressClassName: nginx`. El overlay `eks` usa las imágenes de ECR `v1.0.0`, un **ExternalSecret** que lee de Secrets Manager y un Ingress **ALB**.

## 3. Levantar todo en AWS

```bash
aws configure                                    # tus llaves (región us-east-1)
cp infra/main/terraform.tfvars.example infra/main/terraform.tfvars
nano infra/main/terraform.tfvars                 # github_repo y alert_email (admin_principal_arn lo detectan los scripts)
scripts/up.sh                                    # ~25-35 min; al final imprime la URL de CloudFront y el tiempo total
```

`up.sh` hace lo siguiente, en orden:
1. bootstrap del bucket del estado;
2. `terraform apply` con `alb_ready=false`;
3. `aws eks update-kubeconfig`;
4. build y push de las 3 imágenes `v1.0.0` a ECR;
5. `kubectl apply -k k8s/overlays/eks`;
6. espera a que el ALB `precumbre-alb` esté *active*;
7. `terraform apply` con `alb_ready=true` (CloudFront `/api/*` + alarma 5XX);
8. espera a que CloudFront propague e imprime la URL.

`scripts/deploy.sh` vuelve a aplicar solo la parte de Kubernetes, sin tocar la infraestructura.

> Después del apply, **confirma la suscripción de SNS** en el correo que te llega ("AWS Notification - Subscription Confirmation"). Sin ese paso no te llegan las alarmas.

### Probar la alarma de 5XX
```bash
URL=$(terraform -chdir=infra/main output -raw cloudfront_url)
for i in $(seq 1 20); do curl -s -o /dev/null -w '%{http_code} ' $URL/api/cursos/test/error; done
# En 1-3 minutos la alarma precumbre-alb-5xx pasa a ALARM y llega el correo
```

### Prueba de carga y HPA
```bash
kubectl -n precumbre get hpa matriculas-svc -w          # terminal 1
k6 run -e BASE_URL=$URL loadtest/k6.js                  # terminal 2 (~3.5 min)
# Sin k6: docker run --rm -i -e BASE_URL=$URL grafana/k6 run - < loadtest/k6.js
# Con hey: hey -z 3m -c 50 "$URL/api/matriculas"
```

## 4. Destruir todo

```bash
scripts/down.sh          # kubectl delete (el ALB se borra) → terraform destroy → verificación de recursos residuales
scripts/down.sh --todo   # además borra el bucket del estado
```

`down.sh` borra primero los recursos de Kubernetes y **espera a que desaparezcan el ALB y sus target groups**. Si no lo hiciera, las ENIs del ALB bloquearían el borrado de la VPC. Al final verifica con AWS CLI que no queden EKS, ALB, NAT, Elastic IPs, volúmenes EBS, instancias, RDS, snapshots de RDS, CloudFront, ENIs ni la VPC.

## 5. CI/CD con GitHub Actions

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

## Control de costos

| Medida | Dónde |
|---|---|
| Se levanta solo para la demostración y se **destruye el mismo día** con `scripts/down.sh` | `scripts/` |
| **Un solo NAT Gateway** (no uno por AZ) | `infra/main/vpc.tf` |
| Nodos `t3.small` (2) y RDS `db.t4g.micro` Single-AZ, sin backups ni snapshot final | `eks.tf`, `rds.tf` |
| Un **solo ALB** para los 3 servicios (Ingress agrupado) y CloudFront `PriceClass_100` | `k8s/overlays/eks`, `frontend.tf` |
| EKS en `support_type = STANDARD` (sin extended support) y sin logs del plano de control | `eks.tf` |
| ECR con `force_delete` y S3 con `force_destroy`: el destroy no se bloquea | `ecr.tf`, `frontend.tf` |
| **AWS Budget de 10 USD al mes**, con aviso al 80 % real y al 100 % del pronóstico | `monitoring.tf` |
| Bitácora de horas y créditos | [`docs/costos.md`](docs/costos.md) |

Costo estimado con todo encendido: **~0.23–0.25 USD por hora** (EKS 0.10 + NAT 0.045 + 2 × t3.small 0.042 + ALB 0.0225 + RDS 0.016 + otros).

## Checklist de evidencias por fase

| Fase | Evidencia (captura) |
|---|---|
| 1. Caso | `docs/caso.md` y la estructura del repositorio |
| 2. Microservicios y compose | `docker compose ps` (healthy) y los curl de los casos de uso, incluido *"Sin vacantes"* |
| 3. Kubernetes local | `kubectl -n precumbre get all` y `get hpa` en kind |
| 4. Terraform | `terraform apply` terminado (outputs) y la consola de AWS: VPC, EKS (2 nodos), **RDS con "Publicly accessible: No"**, ECR, CloudFront, Secrets Manager |
| 5. Despliegue | `kubectl -n precumbre get all`, `kubectl -n precumbre describe ingress precumbre`, `get externalsecret` (SecretSynced) y el ALB activo en la consola |
| 5. Casos de uso | El frontend en `https://xxxx.cloudfront.net`: registrar un alumno y un curso, matricular, *"Sin vacantes"*, anular y ver el historial. Las versiones aparecen en el pie |
| 6. CI/CD | El pipeline en verde en *Actions*, la nueva etiqueta en ECR, el `rollout` y el pie de página con `matriculas v1.0.N` y el nuevo mensaje |
| 7. Carga y monitoreo | El resumen de k6, `kubectl get hpa -w` escalando (2 → más réplicas), la alarma 5XX en ALARM y el **correo recibido** |
| Cierre | La salida de `scripts/down.sh` (✔ en todas las verificaciones), la consola vacía (EC2, VPC, RDS, CloudFront) y `docs/costos.md` completado |

## Estructura del repositorio

```
services/{alumnos,cursos,matriculas}-svc/   app/ (FastAPI), tests/, Dockerfile multi-stage (USER 10001), requirements*.txt
frontend/                                   index.html, app.js, styles.css (SPA vanilla con pestañas)
docker-compose.yml, compose/                postgres:16 + init de esquemas, nginx (proxy /api/*)
k8s/base, k8s/overlays/{kind,eks}           kustomize
infra/bootstrap, infra/main                 Terraform (estado en S3 con use_lockfile)
scripts/                                    up.sh, deploy.sh, down.sh, kind.sh, comun.sh
.github/workflows/deploy-matriculas.yml     CI/CD con OIDC
loadtest/k6.js                              prueba de carga
docs/                                       caso, componentes, costos, ADR, arquitectura (.drawio y .png)
```

### Exportar el diagrama a PNG
- **draw.io desktop** (`yay -S drawio-desktop-bin`): `drawio -x -f png -s 2 -o docs/arquitectura.png docs/arquitectura.drawio`
- **Sin instalar nada:** `docker run --rm --shm-size=1g -v "$PWD/docs:/data" rlespinasse/drawio-desktop-headless -x -f png -s 2 -o /data/arquitectura.png /data/arquitectura.drawio`
- **En la web:** abre <https://app.diagrams.net> → *File → Open* → `docs/arquitectura.drawio` → *File → Export as → PNG*.

## Seguridad
- **Ningún secreto en Git:** `.gitignore` excluye `*.tfstate*`, `.terraform/`, `terraform.tfvars`, `backend.hcl`, `params.env`, `.env` y `kubeconfig*`. Para todos ellos hay plantillas `*.example`.
- La contraseña de RDS la genera AWS en **Secrets Manager**, y External Secrets (con Pod Identity) la sincroniza al Secret `db-credentials`.
- RDS es privado y su SG solo acepta el puerto 5432 desde el SG de los nodos de EKS.
- Los contenedores corren como no root (`USER 10001`, `runAsNonRoot`), con el sistema de archivos de solo lectura y `drop: ALL`.
- El CI/CD no usa llaves: el rol OIDC solo se puede asumir desde la rama `main` de este repo, y solo puede editar el namespace `precumbre`.
