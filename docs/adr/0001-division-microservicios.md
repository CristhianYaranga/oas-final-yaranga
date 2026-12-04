# ADR 0001: División en alumnos / cursos / matrículas

- **Estado:** Aceptado · **Fecha:** 2026-12-04 · **Autor:** Cristhian Yaranga Julian

## Contexto
PreU Cumbre lleva las matrículas en Excel y WhatsApp, y sus cupos se sobrevenden. La práctica exige al menos 3 microservicios, cada uno con una sola responsabilidad, su propia API REST y sus propios datos. Hay que decidir dónde poner las fronteras para que cada servicio se pueda desplegar y escalar por separado, sin terminar en un "monolito distribuido".

## Opciones evaluadas
| Opción | A favor | En contra |
|---|---|---|
| A. Monolito modular | Lo más simple, sin llamadas de red | No cumple el enunciado y no escala por partes |
| B. Dividir por capas técnicas (API / lógica / datos) | Familiar | Cada cambio toca todos los servicios: acoplamiento máximo |
| **C. Dividir por capacidad de negocio: alumnos, cursos (catálogo y cupos) y matrículas (proceso)** | Cada servicio es dueño de un concepto y de sus datos; el cupo vive con el curso | La matrícula necesita llamar a los otros dos por HTTP |
| D. Juntar cursos y matrículas en un servicio | Sin llamadas entre servicios para el cupo | Mezcla el catálogo (pocas escrituras) con el proceso (picos en temporada de matrícula) |

## Decisión
Opción **C**:
- **alumnos-svc:** datos personales y DNI único. Cambian poco.
- **cursos-svc:** catálogo, precios y **el contador de cupos**. Es el único que puede modificar los cupos, mediante `reservar-cupo` y `liberar-cupo`.
- **matriculas-svc:** orquesta el proceso. Valida el alumno (REST), reserva el cupo (REST), guarda la matrícula con el monto y, si algo falla, compensa liberando el cupo. Es el servicio con más carga en temporada de admisión, por eso solo él tiene **HPA**.

## Consecuencias
- ✅ Cada servicio tiene su propio despliegue, imagen, esquema y escalado. El CI/CD de matrículas no toca a los otros dos.
- ✅ La regla "no sobrevender" se resuelve en un solo lugar: cursos-svc.
- ⚠️ Hay acoplamiento temporal: si cursos-svc o alumnos-svc caen, matricular devuelve **503** (hay timeout de 3 s, no se queda colgado). Las consultas siguen funcionando.
- ⚠️ No hay transacción distribuida: se usa compensación (liberar el cupo). Si la compensación falla, queda registrado en los logs.

## Costo
No cambia el costo de AWS: los 3 servicios comparten el mismo clúster EKS (2 × t3.small). Lo que aumenta son los pods (6 en reposo, hasta 10 con el HPA), y eso se controla con `requests` pequeños (100m de CPU y 128Mi).
