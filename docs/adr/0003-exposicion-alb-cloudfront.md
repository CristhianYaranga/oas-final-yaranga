# ADR 0003: Exposición con Ingress ALB + CloudFront `/api/*` en un solo dominio

- **Estado:** Aceptado · **Fecha:** 2026-12-04 · **Autor:** Cristhian Yaranga Julian

## Contexto
El frontend es estático (HTML, CSS y JS) y llama a rutas relativas `/api/...`. Los 3 microservicios corren en EKS. Se necesita HTTPS público, sin comprar dominio ni certificado, sin CORS y con el menor número de balanceadores posible.

## Opciones evaluadas
| Opción | A favor | En contra |
|---|---|---|
| A. Un Service `LoadBalancer` (NLB/CLB) por microservicio | Simple | 3 balanceadores (~3 × 0.0225 USD/h), 3 dominios, CORS y sin HTTPS |
| B. Frontend en S3 + API en un ALB con un dominio distinto | Dos piezas claras | Hace falta CORS; el ALB sin certificado propio solo da HTTP (contenido mixto) |
| C. API Gateway + VPC Link | Muy completo | Más piezas y más costo; no aporta nada para 3 servicios |
| **D. Un Ingress ALB (AWS Load Balancer Controller) para los 3 servicios, más CloudFront con dos orígenes: S3 (OAC) para `/*` y ALB para `/api/*`** | **Un solo dominio `*.cloudfront.net` con HTTPS gratis, sin CORS y un solo ALB** | CloudFront tiene que conocer el ALB, que crea Kubernetes y no Terraform |

## Decisión
Opción **D**:
- **Ingress** `ingressClassName: alb` con `load-balancer-name: precumbre-alb`, `group.name: precumbre`, `target-type: ip` (el tráfico va directo a la IP de cada pod) y `scheme: internet-facing`. Cada Service define su `healthcheck-path` (`/api/<svc>/health`).
- El ALB **no reescribe rutas**, así que cada servicio sirve todo bajo su prefijo (`/api/alumnos`, `/api/cursos`, `/api/matriculas`), y `/health` responde también en `/api/<svc>/health`.
- **Huevo y gallina:** el ALB no existe hasta que se aplica el Ingress. Lo resuelve la variable `alb_ready` (false por defecto). `up.sh` hace un primer apply, despliega en Kubernetes, espera a que el ALB esté `active` y hace un segundo apply con `alb_ready=true`. En ese segundo apply, `data "aws_lb"` encuentra el ALB por su nombre y CloudFront agrega el origen y el comportamiento `/api/*` (política *CachingDisabled* y *AllViewerExceptHostHeader*, todos los métodos). En ese mismo apply se crea la alarma de 5XX.
- S3 queda **privado**, con Origin Access Control: solo esa distribución puede leer el bucket.

## Restricción del entorno: AWS Academy Learner Lab
La cuenta del curso es un **Learner Lab**, donde el rol asumido `voclabs` **no puede crear recursos IAM** (usuarios, roles, políticas, instance profiles ni proveedores OIDC). Esto obliga a tres adaptaciones:

| Pieza | En una cuenta propia (diseño ideal) | En el Learner Lab (lo implementado) |
|---|---|---|
| Rol del clúster y de los nodos | Roles dedicados que crea el módulo `terraform-aws-modules/eks` | Rol existente **`LabRole`** (`data "aws_iam_role" "lab"`) con recursos `aws_eks_cluster` / `aws_eks_node_group` directos: el módulo siempre ejecuta `iam:GetRole` sobre el rol que llama, y el lab lo **niega explícitamente** para `voclabs` |
| Acceso de administrador a EKS | Access entries por principal | `bootstrap_cluster_creator_admin_permissions = true`: quien crea el clúster (`voclabs`) queda como admin |
| Políticas administradas de CloudFront | `data "aws_cloudfront_cache_policy"` por nombre | IDs fijos en `locals` (el lab niega `cloudfront:ListCachePolicies`) |
| **Exposición pública (esta decisión)** | **CloudFront** (`/*` → S3 con OAC, `/api/*` → ALB), HTTPS en `*.cloudfront.net` | El lab **niega CloudFront por completo** (incluso `cloudfront:ListDistributions`). Con `enable_cloudfront = false`, el frontend corre en EKS (Deployment `frontend`, nginx sin root) y el **mismo Ingress ALB** enruta `/` al frontend y `/api/*` a los servicios: se mantiene **un solo dominio sin CORS**, pero es el DNS del ALB y **por HTTP** |
| Permisos del AWS LB Controller y de ESO | Pod Identity o IRSA con políticas mínimas | **Credenciales del nodo** (`LabRole`) leídas por IMDSv2 con `http_put_response_hop_limit = 2`; ClusterSecretStore sin `auth` |
| CI/CD de GitHub Actions | **OIDC** + rol limitado a `repo:<owner>/<repo>:ref:refs/heads/main`, sin llaves guardadas | **Credenciales temporales del lab** en los secrets `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` y `AWS_SESSION_TOKEN` |

Consecuencias de la restricción: (0) en el lab la aplicación se publica en `http://precumbre-alb-….elb.amazonaws.com` (sin HTTPS, porque no hay dominio propio para un certificado de ACM); el código de S3 + CloudFront queda en `infra/main/frontend.tf` y se activa con `enable_cloudfront = true` en una cuenta propia; (1) todos los pods de los nodos *podrían* usar `LabRole`, que tiene más permisos de los necesarios (no hay mínimo privilegio); (2) los secrets de GitHub **caducan con la sesión del lab (~4 h)** y hay que recargarlos con `gh secret set` antes de cada demostración; (3) como el pipeline usa el mismo rol `voclabs` que creó el clúster, tiene permisos de administrador de EKS en lugar de `Edit` solo en el namespace `precumbre`. El código deja documentado el diseño ideal para migrarlo a una cuenta propia.

## Consecuencias
- ✅ Un único dominio HTTPS para la demostración y para la prueba de carga (`BASE_URL`).
- ✅ El frontend no tiene ninguna URL fija: igual que en compose (nginx) y en kind (ingress-nginx).
- ⚠️ El tramo CloudFront → ALB va por HTTP. En producción se usaría un certificado de ACM en el ALB y `https-only`.
- ⚠️ El ALB también se puede alcanzar directamente por su DNS. Mejora pendiente: limitar su SG al *prefix list* de CloudFront o validar una cabecera secreta.
- ⚠️ `down.sh` debe borrar el Ingress **antes** del `terraform destroy`. Si no, el ALB y sus ENIs bloquean el borrado de la VPC.

## Costo
1 ALB (~0.0225 USD/h + LCU) en lugar de 3. CloudFront con `PriceClass_100` queda dentro de la capa gratuita para el tráfico de la demostración. No hace falta Route 53 ni ACM.
