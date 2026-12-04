-- Se ejecuta solo la primera vez que arranca el contenedor postgres (volumen vacío).
-- Un esquema por microservicio. Los servicios también hacen CREATE SCHEMA IF NOT EXISTS al arrancar.
CREATE SCHEMA IF NOT EXISTS alumnos;
CREATE SCHEMA IF NOT EXISTS cursos;
CREATE SCHEMA IF NOT EXISTS matriculas;
