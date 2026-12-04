# Tabla de componentes: PreU Cumbre en AWS

| Componente | Servicio AWS | Por qué |
|---|---|---|
| Frontend (HTML/CSS/JS) | **Pods en EKS** (nginx sin root, imagen en ECR) · *cuenta propia: Amazon S3 privado* | En el Learner Lab no hay CloudFront: el ALB sirve `/` desde 2 pods nginx. Con `enable_cloudfront = true` se usa S3 privado (OAC) |
| Entrada única | **Application Load Balancer** (Learner Lab) · *cuenta propia: Amazon CloudFront* | Un solo dominio para el frontend y la API, sin CORS (ADR 0003). El lab niega CloudFront; con cuenta propia, CloudFront da HTTPS gratis en `*.cloudfront.net` |
| Balanceo hacia los pods | **Application Load Balancer** (creado por el AWS Load Balancer Controller) | Un ALB para el frontend y los 3 servicios, con enrutamiento por ruta (`/api/<svc>` y `/`), `target-type: ip` y health check por servicio |
| Red | **Amazon VPC** (2 AZ, subredes públicas y privadas, **1 NAT Gateway**, Internet Gateway) | Los nodos y RDS quedan en subredes privadas. Un solo NAT para ahorrar (~0.045 USD/h) |
| Orquestación de contenedores | **Amazon EKS** + node group administrado (2 × `t3.small`, AL2023) | Kubernetes gestionado: Deployments, Services, HPA, Ingress, probes y rollouts. Recursos `aws_eks_*` directos (Learner Lab); el rol que crea el clúster (voclabs) queda como admin con `bootstrap_cluster_creator_admin_permissions` |
| alumnos-svc / cursos-svc / matriculas-svc | Pods en **EKS** (FastAPI, Python 3.12) | Un microservicio por capacidad de negocio (ADR 0001), con 2 réplicas cada uno |
| Escalado automático | **HPA** + metrics-server (en EKS) | matriculas-svc escala de 2 a 6 réplicas con CPU al 50 %, para la temporada de matrícula |
| Base de datos | **Amazon RDS for PostgreSQL 16** (`db.t4g.micro`, 20 GB gp3, Single-AZ, privada) | Relacional gestionada. Un esquema por servicio en una sola instancia para ahorrar (ADR 0002) |
| Credenciales de la BD | **AWS Secrets Manager** + External Secrets Operator | RDS genera y guarda la contraseña (`manage_master_user_password`; alternativa `rds_managed_password = false`: la genera Terraform); ESO la copia al Secret `db-credentials`. Nunca va a Git |
| Permisos de clúster, nodos y add-ons | **IAM: rol existente `LabRole`** (AWS Academy) | El Learner Lab no permite crear roles: clúster y nodos usan `LabRole`, y el LBC y ESO usan las credenciales del nodo por IMDSv2 (hop limit 2). En una cuenta propia: roles dedicados + Pod Identity |
| Imágenes de contenedor | **Amazon ECR** (3 repos, etiquetas `IMMUTABLE`, escaneo al subir) | Registro privado en la misma región. Cada versión es una etiqueta nueva (`v1.0.<run>`) |
| CI/CD | **GitHub Actions** + credenciales temporales del lab (secrets) | Build, push y rollout. El lab no permite el proveedor OIDC; en una cuenta propia se usaría OIDC sin llaves guardadas |
| Estado de Terraform | **Amazon S3** (versionado, cifrado, bloqueo público, `use_lockfile`) | Estado remoto y bloqueado, sin DynamoDB (Terraform ≥ 1.10) |
| Monitoreo | **Amazon CloudWatch** (alarmas de CPU de RDS > 70 % y de 5XX del ALB ≥ 1/min) | Detectar saturación de la BD y errores del servicio |
| Notificaciones | **Amazon SNS** (suscripción por correo) | Avisar al responsable cuando cambia el estado de una alarma |
| Control de costos | **AWS Budgets** (10 USD al mes, opcional con `enable_budget`) | En el Learner Lab no está disponible: el control es el tope de créditos del lab + `scripts/down.sh` + `docs/costos.md` |
