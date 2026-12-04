# Caso de negocio: PreU Cumbre

**Curso:** OAS (Orquestadores y Automatización de Software) · S13 · AP10
**Alumno:** Cristhian Yaranga Julian

## 1. El problema

**PreU Cumbre** es una academia preuniversitaria que prepara a estudiantes para el examen de admisión de universidades del Perú (UNI, San Marcos, Villarreal, etc.). Ofrece ciclos por área (Ciencias, Letras e Ingeniería) en varios turnos, y cada ciclo tiene un número limitado de vacantes, que depende del aforo del aula y del docente asignado.

Hoy la academia lleva las matrículas en **hojas de Excel** y atiende las consultas por **WhatsApp**. Esto le genera tres problemas concretos:

- **Cupos sobrevendidos:** dos personas (la secretaria y un asesor, por ejemplo) matriculan a la vez sobre copias distintas del Excel. El ciclo termina con más alumnos que asientos, y hay que llamar a familias para reubicarlas o devolverles el dinero.
- **Falta de información para el alumno:** los alumnos y sus padres no saben si un ciclo todavía tiene vacantes ni en qué cursos están matriculados. Todo se pregunta por WhatsApp y la secretaria pierde horas contestando lo mismo.
- **Sin historial confiable:** las anulaciones no devuelven el cupo de forma ordenada y no queda registro de cuánto pagó cada alumno por cada ciclo.

### ¿Quién usa el sistema?

| Usuario | Qué necesita |
|---|---|
| **Secretaria de la academia** | Registrar alumnos (con DNI único), registrar cursos/ciclos con su precio y su número de cupos, matricular alumnos sin riesgo de sobreventa y anular matrículas devolviendo el cupo. |
| **Alumnos y padres** | Consultar la oferta de cursos con las vacantes disponibles en tiempo real y revisar el historial de matrículas del alumno. |

La solución es una aplicación web con tres microservicios desplegada en AWS (EKS + ALB + RDS, en una cuenta de AWS Academy Learner Lab). El control de cupos es **atómico**, así que ya no es posible vender más vacantes de las que existen.

## 2. Casos de uso

1. **Registrar un alumno.** La secretaria ingresa nombres, DNI (único), teléfono, correo y carrera objetivo. Si el DNI ya existe, el sistema responde 409.
2. **Registrar un curso y ver las vacantes.** La secretaria crea un curso (nombre, área, turno, docente, precio y cupos totales). Cualquier usuario ve los cursos como tarjetas con una barra de cupos ocupados/totales.
3. **Matricular a un alumno en un curso.** `matriculas-svc` valida que el alumno exista (llama a `alumnos-svc`), reserva un cupo de forma atómica (llama a `cursos-svc`) y guarda la matrícula con el monto, que es el precio del curso. Si el alumno ya está matriculado en ese curso, responde 409 y libera el cupo.
4. **Anular una matrícula y ver el historial.** Al anular una matrícula se libera el cupo en `cursos-svc`. La matrícula queda en estado `ANULADA` dentro del historial del alumno.
5. **(Extra) Matricular en un curso lleno.** Si el curso no tiene vacantes, el sistema responde 409 con el mensaje claro **"Sin vacantes"** y no se crea la matrícula.

## 3. Microservicios

| Microservicio | Responsabilidad | Endpoints | Datos (esquema.tablas) |
|---|---|---|---|
| `alumnos-svc` | Registro y consulta de alumnos | `GET /api/alumnos`, `POST /api/alumnos`, `GET /api/alumnos/{id}`, `GET /health` (`/api/alumnos/health`) | `alumnos.alumnos` (id, nombres, dni único, telefono, email, carrera_objetivo, creado_en) |
| `cursos-svc` | Catálogo de cursos/ciclos y control de cupos | `GET /api/cursos`, `POST /api/cursos`, `GET /api/cursos/{id}`, `POST /api/cursos/{id}/reservar-cupo` *(interno)*, `POST /api/cursos/{id}/liberar-cupo` *(interno)*, `GET /api/cursos/test/error` *(solo para probar la alarma 5XX)*, `GET /health` | `cursos.cursos` (id, nombre, area, turno, docente, precio, cupos_totales, cupos_ocupados) |
| `matriculas-svc` | Matrícula y anulación; coordina a los otros dos servicios por HTTP | `GET /api/matriculas` (filtro `?alumno_id=`), `POST /api/matriculas`, `GET /api/matriculas/{id}`, `POST /api/matriculas/{id}/anular`, `GET /health` | `matriculas.matriculas` (id, alumno_id, curso_id, monto, estado, creado_en, anulado_en). `alumno_id` y `curso_id` son referencias lógicas, **sin FK entre esquemas**. |

**Reglas de datos:** hay una sola instancia de RDS PostgreSQL con un esquema por microservicio. Cada servicio crea únicamente sus propias tablas en su esquema (`CREATE SCHEMA IF NOT EXISTS`) y ninguno lee las tablas de otro: toda la información ajena se obtiene mediante la API REST del servicio dueño de esos datos.
