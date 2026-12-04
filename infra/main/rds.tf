# RDS PostgreSQL: una instancia, un esquema por microservicio (los crea cada servicio al arrancar)
resource "aws_db_subnet_group" "postgres" {
  name       = "${var.nombre}-db-subnets"
  subnet_ids = module.vpc.private_subnets
}

# Solo acepta 5432 desde el security group del clúster EKS, que EKS adjunta a los nodos
# (los pods usan las ENI de los nodos con la VPC CNI)
resource "aws_security_group" "rds" {
  name        = "${var.nombre}-rds-sg"
  description = "PostgreSQL solo desde los nodos de EKS"
  vpc_id      = module.vpc.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "rds_desde_eks" {
  security_group_id            = aws_security_group.rds.id
  referenced_security_group_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "PostgreSQL desde nodos EKS"
}

locals {
  db_usuario = "precumbre_admin"
}

# ---------- Alternativa si el Learner Lab no permite manage_master_user_password ----------
# Con rds_managed_password = false, Terraform genera la contraseña y la guarda en Secrets Manager
# con el MISMO formato que usa RDS ({"username","password"}), así el ExternalSecret no cambia.
# La contraseña queda en el estado remoto (S3 cifrado, sin acceso público), nunca en Git ni en tfvars.
resource "random_password" "db" {
  count            = var.rds_managed_password ? 0 : 1
  length           = 24
  special          = true
  override_special = "!#$%^&*()-_=+[]{}<>:?" # RDS no admite / @ " ni espacios
}

resource "aws_secretsmanager_secret" "db" {
  count                   = var.rds_managed_password ? 0 : 1
  name_prefix             = "${var.nombre}-db-credentials-"
  description             = "Credenciales de RDS de PreU Cumbre (generadas por Terraform)"
  recovery_window_in_days = 0 # se borra al instante en el destroy
}

resource "aws_secretsmanager_secret_version" "db" {
  count     = var.rds_managed_password ? 0 : 1
  secret_id = aws_secretsmanager_secret.db[0].id
  secret_string = jsonencode({
    username = local.db_usuario
    password = random_password.db[0].result
  })
}

resource "aws_db_instance" "postgres" {
  identifier     = "${var.nombre}-db"
  engine         = "postgres"
  engine_version = "16"
  instance_class = "db.t4g.micro"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = "precumbre"
  username = local.db_usuario
  # Opción por defecto: AWS genera y guarda la contraseña en Secrets Manager (nunca en tfvars)
  manage_master_user_password = var.rds_managed_password ? true : null
  password                    = var.rds_managed_password ? null : random_password.db[0].result

  multi_az               = false
  publicly_accessible    = false
  db_subnet_group_name   = aws_db_subnet_group.postgres.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  # Entorno de práctica: sin backups ni snapshot final, para crear y destruir rápido y sin costo residual
  backup_retention_period  = 0
  skip_final_snapshot      = true
  delete_automated_backups = true
  deletion_protection      = false
  apply_immediately        = true
}

locals {
  # ARN del secreto que lee External Secrets (gestionado por RDS o generado por Terraform)
  rds_secret_arn = var.rds_managed_password ? aws_db_instance.postgres.master_user_secret[0].secret_arn : aws_secretsmanager_secret.db[0].arn
}
