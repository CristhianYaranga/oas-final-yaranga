"""Conexión a PostgreSQL e inicialización del esquema propio del servicio."""
import logging
import time
from collections.abc import Callable, Iterator

from sqlalchemy import Connection, MetaData, create_engine, text
from sqlalchemy.engine import URL
from sqlalchemy.exc import DBAPIError
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from .config import settings

log = logging.getLogger("db")

# URL.create escapa la contraseña: la que genera RDS en Secrets Manager trae caracteres especiales
url = URL.create(
    "postgresql+psycopg",
    username=settings.db_user,
    password=settings.db_password,
    host=settings.db_host,
    port=settings.db_port,
    database=settings.db_name,
)
engine = create_engine(
    url,
    pool_pre_ping=True,
    pool_size=5,
    max_overflow=5,
    connect_args={"sslmode": settings.db_sslmode, "connect_timeout": 5},
)
SessionLocal = sessionmaker(engine, expire_on_commit=False)


class Base(DeclarativeBase):
    # Todas las tablas del servicio viven en SU esquema (alumnos / cursos / matriculas)
    metadata = MetaData(schema=settings.db_schema)


def get_db() -> Iterator[Session]:
    """Dependencia de FastAPI: una sesión por petición (rollback automático al cerrar)."""
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def init_db(seed: Callable[[Connection], None] | None = None, intentos: int = 30) -> None:
    """Crea el esquema y las tablas del servicio al arrancar.

    Usa un advisory lock para que dos réplicas que arrancan a la vez no choquen
    al crear el esquema. Reintenta mientras la base de datos no esté lista.
    """
    for intento in range(1, intentos + 1):
        try:
            with engine.begin() as conn:
                conn.execute(text("SELECT pg_advisory_xact_lock(hashtext(:k))"), {"k": settings.db_schema})
                conn.execute(text(f'CREATE SCHEMA IF NOT EXISTS "{settings.db_schema}"'))
                Base.metadata.create_all(conn)
                if seed:
                    seed(conn)
            log.info("Esquema '%s' listo", settings.db_schema)
            return
        except DBAPIError as exc:
            log.warning("BD no disponible (intento %d/%d): %s", intento, intentos, exc.__class__.__name__)
            time.sleep(2)
    raise RuntimeError("No se pudo inicializar la base de datos")
