locals {
  servicios = ["alumnos-svc", "cursos-svc", "matriculas-svc"]
}

# Un repositorio por microservicio. Etiquetas inmutables: cada versión es una imagen nueva (v1.0.<run>)
resource "aws_ecr_repository" "svc" {
  for_each = toset(local.servicios)

  name                 = "${var.nombre}/${each.key}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}
