# ADR 0002: RDS PostgreSQL con un esquema por servicio y control de cupos sin leer tablas ajenas

- **Estado:** Aceptado · **Fecha:** 2026-12-04 · **Autor:** Cristhian Yaranga Julian

## Contexto
Cada microservicio debe ser dueño de sus datos, pero el presupuesto es de unos 10 USD al mes y el entorno se levanta y se destruye en el día. Además, hay que evitar la sobreventa de cupos cuando varias matrículas llegan al mismo tiempo.

## Opciones evaluadas
| Opción | Costo aprox. | Aislamiento | Comentario |
|---|---|---|---|
| A. Una instancia RDS por servicio | 3 × ~0.016 USD/h | Total | Triplica el costo y el tiempo de creación (~3 × 6 min) |
| **B. Una instancia RDS con un esquema por servicio** | ~0.016 USD/h | Lógico (esquema) | Barato. El aislamiento depende de la disciplina del código |
| C. Postgres dentro de EKS (StatefulSet) | Sin RDS | Total | Sin backups gestionados, se pierde al destruir y compite por la RAM de los t3.small |
| D. DynamoDB | Pago por uso | Total | Cambia el modelo relacional y las validaciones (DNI único, CHECK de cupos) |

## Decisión
Opción **B**: una instancia **RDS PostgreSQL 16 `db.t4g.micro`**, Single-AZ y privada, con los esquemas `alumnos`, `cursos` y `matriculas`.
- Cada servicio recibe `DB_SCHEMA` y al arrancar ejecuta `CREATE SCHEMA IF NOT EXISTS` y `create_all` **solo de sus tablas**, dentro de un `pg_advisory_xact_lock` para que 2 réplicas no choquen. Elegí esto en lugar de un Job de Kubernetes porque es más simple: funciona igual en compose, en kind y en EKS, y no hay que coordinar en qué orden arranca cada cosa.
- `matriculas` guarda `alumno_id` y `curso_id` como **referencias lógicas, sin FK entre esquemas**. Toda la información de otro servicio se obtiene por su API REST.
- **Control de cupos sin leer tablas ajenas:** matriculas-svc nunca lee `cursos.cursos`. Llama a `POST /api/cursos/{id}/reservar-cupo`, y cursos-svc hace un **UPDATE atómico**:
  `UPDATE cursos SET cupos_ocupados = cupos_ocupados + 1 WHERE id = :id AND cupos_ocupados < cupos_totales RETURNING *`.
  Si no se actualiza ninguna fila, responde 409 "Sin vacantes". Además hay un `CHECK (cupos_ocupados BETWEEN 0 AND cupos_totales)` como segunda defensa, y un índice único parcial `(alumno_id, curso_id) WHERE estado='ACTIVA'` que impide matricular dos veces al mismo alumno en el mismo curso.
- La contraseña la genera RDS en **Secrets Manager** (`manage_master_user_password`), External Secrets la copia al Secret `db-credentials`, y nunca aparece en Git ni en tfvars. Como alternativa, si el Learner Lab bloquea esa opción, `rds_managed_password = false` hace que Terraform genere la contraseña (`random_password`) y la guarde en un secreto de Secrets Manager con el mismo formato `{username, password}`. En ese caso solo queda en el estado remoto, que está cifrado en S3 y sin acceso público.

## Consecuencias
- ✅ Probado: 10 matrículas simultáneas sobre un curso de 2 cupos dan 2 creadas y 8 rechazadas. No hay sobreventa.
- ✅ Separar un esquema a su propia instancia más adelante solo requiere cambiar `DB_HOST`.
- ⚠️ Los 3 servicios usan el mismo usuario maestro. En producción habría un rol de BD por servicio, con `GRANT` solo sobre su esquema.
- ⚠️ Single-AZ y sin backups (`backup_retention_period = 0`) son aceptables solo en un entorno de práctica.

## Costo
`db.t4g.micro` cuesta ~0.016 USD/h más 20 GB de gp3 (~0.08 USD por día). El secreto gestionado cuesta ~0.40 USD al mes, prorrateado. Frente a la opción A, ahorra ~0.032 USD/h.
