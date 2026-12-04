# RDS PostgreSQL: una instancia, un esquema por microservicio (los crea cada servicio al arrancar)
resource "aws_db_subnet_group" "postgres" {
  name       = "${var.nombre}-db-subnets"
  subnet_ids = module.vpc.private_subnets
}

# Solo acepta 5432 desde el security group de los nodos de EKS (los pods usan las ENI de los nodos)
resource "aws_security_group" "rds" {
  name        = "${var.nombre}-rds-sg"
  description = "PostgreSQL solo desde los nodos de EKS"
  vpc_id      = module.vpc.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "rds_desde_eks" {
  security_group_id            = aws_security_group.rds.id
  referenced_security_group_id = module.eks.node_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "PostgreSQL desde nodos EKS"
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
  username = "precumbre_admin"
  # AWS genera y guarda la contraseña en Secrets Manager (nunca en tfvars ni en el estado)
  manage_master_user_password = true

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
