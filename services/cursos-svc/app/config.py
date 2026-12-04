"""Configuración del microservicio, leída solo de variables de entorno (12-factor)."""
import os
import re


class Settings:
    def __init__(self) -> None:
        # Conexión a PostgreSQL (en AWS: RDS; en local: contenedor postgres)
        self.db_host = os.getenv("DB_HOST", "localhost")
        self.db_port = int(os.getenv("DB_PORT", "5432"))
        self.db_name = os.getenv("DB_NAME", "precumbre")
        self.db_user = os.getenv("DB_USER", "precumbre")
        self.db_password = os.getenv("DB_PASSWORD", "")
        self.db_schema = os.getenv("DB_SCHEMA", "public")
        self.db_sslmode = os.getenv("DB_SSLMODE", "prefer")
        # URLs de otros microservicios (solo las usa matriculas-svc, vía Service de K8s)
        self.alumnos_url = os.getenv("ALUMNOS_URL", "http://alumnos-svc:8000").rstrip("/")
        self.cursos_url = os.getenv("CURSOS_URL", "http://cursos-svc:8000").rstrip("/")
        self.http_timeout = float(os.getenv("HTTP_TIMEOUT", "3"))
        # Versión visible en /health y en el pie del frontend (demostración de CI/CD)
        self.app_version = os.getenv("APP_VERSION", "dev")
        # Datos de ejemplo (solo cursos-svc los usa)
        self.seed = os.getenv("SEED", "false").lower() in ("1", "true", "yes", "si")

        # El esquema se interpola en DDL: se valida para evitar inyección SQL
        if not re.fullmatch(r"[a-z_][a-z0-9_]{0,62}", self.db_schema):
            raise ValueError(f"DB_SCHEMA inválido: {self.db_schema!r}")


settings = Settings()
