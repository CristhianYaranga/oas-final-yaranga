"""cursos-svc: catálogo de cursos/ciclos y control atómico de cupos."""
import logging
from contextlib import asynccontextmanager
from decimal import Decimal
from typing import Annotated, Literal

from fastapi import Depends, FastAPI, HTTPException
from pydantic import BaseModel, ConfigDict, Field, PlainSerializer, computed_field
from sqlalchemy import CheckConstraint, Connection, Numeric, String, func, insert, select, update
from sqlalchemy.orm import Mapped, Session, mapped_column

from .config import settings
from .db import Base, get_db, init_db

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
log = logging.getLogger("cursos")
SERVICIO = "cursos-svc"
PREFIJO = "/api/cursos"


# ---------- Modelo (tabla cursos.cursos) ----------
class Curso(Base):
    __tablename__ = "cursos"
    __table_args__ = (
        # Segunda línea de defensa contra la sobreventa, a nivel de base de datos
        CheckConstraint("cupos_ocupados >= 0 AND cupos_ocupados <= cupos_totales", name="ck_cupos_validos"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    nombre: Mapped[str] = mapped_column(String(150))
    area: Mapped[str] = mapped_column(String(20))
    turno: Mapped[str] = mapped_column(String(20))
    docente: Mapped[str] = mapped_column(String(120))
    precio: Mapped[Decimal] = mapped_column(Numeric(10, 2))
    cupos_totales: Mapped[int]
    cupos_ocupados: Mapped[int] = mapped_column(default=0)


# ---------- Esquemas Pydantic ----------
Area = Literal["Ciencias", "Letras", "Ingeniería"]
Turno = Literal["Mañana", "Tarde", "Noche"]
# El precio se serializa como número en el JSON (no como texto)
Precio = Annotated[Decimal, Field(ge=0, max_digits=10, decimal_places=2),
                   PlainSerializer(float, return_type=float, when_used="json")]


class CursoCrear(BaseModel):
    nombre: str = Field(min_length=3, max_length=150)
    area: Area
    turno: Turno
    docente: str = Field(min_length=2, max_length=120)
    precio: Precio
    cupos_totales: int = Field(ge=1, le=500)


class CursoOut(CursoCrear):
    model_config = ConfigDict(from_attributes=True)
    id: int
    cupos_ocupados: int

    @computed_field
    @property
    def vacantes(self) -> int:
        return self.cupos_totales - self.cupos_ocupados


# ---------- Datos semilla (SEED=true) ----------
CURSOS_SEMILLA = [
    {"nombre": "Ciclo Intensivo UNI – Mañana", "area": "Ingeniería", "turno": "Mañana",
     "docente": "Ing. Rosa Quispe", "precio": Decimal("850.00"), "cupos_totales": 3},
    {"nombre": "Ciclo Anual San Marcos – Letras", "area": "Letras", "turno": "Tarde",
     "docente": "Lic. Jorge Huamán", "precio": Decimal("1200.00"), "cupos_totales": 2},
    {"nombre": "Ciclo Semestral San Marcos – Ciencias", "area": "Ciencias", "turno": "Mañana",
     "docente": "Mg. Lucía Torres", "precio": Decimal("950.00"), "cupos_totales": 4},
    {"nombre": "Repaso Villarreal – Noche", "area": "Ciencias", "turno": "Noche",
     "docente": "Prof. Carlos Mendoza", "precio": Decimal("450.00"), "cupos_totales": 1},
]


def sembrar(conn: Connection) -> None:
    """Inserta los cursos de ejemplo solo si SEED=true y la tabla está vacía."""
    if not settings.seed:
        return
    if conn.execute(select(func.count()).select_from(Curso.__table__)).scalar_one():
        return
    conn.execute(insert(Curso.__table__), [{**c, "cupos_ocupados": 0} for c in CURSOS_SEMILLA])
    log.info("Insertados %d cursos semilla", len(CURSOS_SEMILLA))


# ---------- Aplicación ----------
@asynccontextmanager
async def lifespan(_: FastAPI):
    init_db(seed=sembrar)
    yield


app = FastAPI(title="cursos-svc", version=settings.app_version, lifespan=lifespan,
              docs_url=f"{PREFIJO}/docs", openapi_url=f"{PREFIJO}/openapi.json")


@app.get("/health")
@app.get(f"{PREFIJO}/health")
def health():
    return {"status": "ok", "service": SERVICIO, "version": settings.app_version}


@app.get(f"{PREFIJO}/test/error")
def provocar_error():
    """SOLO PARA PRUEBAS: devuelve 500 a propósito para disparar la alarma 5XX de CloudWatch."""
    raise HTTPException(500, "Error provocado a propósito para probar la alarma 5XX")


@app.get(PREFIJO, response_model=list[CursoOut])
def listar(db: Session = Depends(get_db)):
    return db.scalars(select(Curso).order_by(Curso.id)).all()


@app.post(PREFIJO, response_model=CursoOut, status_code=201)
def crear(datos: CursoCrear, db: Session = Depends(get_db)):
    curso = Curso(**datos.model_dump(), cupos_ocupados=0)
    db.add(curso)
    db.commit()
    db.refresh(curso)
    return curso


@app.get(PREFIJO + "/{curso_id}", response_model=CursoOut)
def obtener(curso_id: int, db: Session = Depends(get_db)):
    curso = db.get(Curso, curso_id)
    if curso is None:
        raise HTTPException(404, "Curso no encontrado")
    return curso


@app.post(PREFIJO + "/{curso_id}/reservar-cupo", response_model=CursoOut)
def reservar_cupo(curso_id: int, db: Session = Depends(get_db)):
    """USO INTERNO (lo llama matriculas-svc). UPDATE atómico: nunca sobrevende.

    UPDATE cursos SET cupos_ocupados = cupos_ocupados + 1
    WHERE id = :id AND cupos_ocupados < cupos_totales RETURNING *
    """
    stmt = (
        update(Curso)
        .where(Curso.id == curso_id, Curso.cupos_ocupados < Curso.cupos_totales)
        .values(cupos_ocupados=Curso.cupos_ocupados + 1)
        .returning(Curso)
        .execution_options(synchronize_session=False)
    )
    curso = db.scalars(stmt).one_or_none()
    if curso is None:
        db.rollback()
        if db.get(Curso, curso_id) is None:
            raise HTTPException(404, "Curso no encontrado")
        raise HTTPException(409, "Sin vacantes")
    db.commit()
    return curso


@app.post(PREFIJO + "/{curso_id}/liberar-cupo", response_model=CursoOut)
def liberar_cupo(curso_id: int, db: Session = Depends(get_db)):
    """USO INTERNO (lo llama matriculas-svc al anular o al compensar un error)."""
    stmt = (
        update(Curso)
        .where(Curso.id == curso_id, Curso.cupos_ocupados > 0)
        .values(cupos_ocupados=Curso.cupos_ocupados - 1)
        .returning(Curso)
        .execution_options(synchronize_session=False)
    )
    curso = db.scalars(stmt).one_or_none()
    if curso is None:
        db.rollback()
        if db.get(Curso, curso_id) is None:
            raise HTTPException(404, "Curso no encontrado")
        raise HTTPException(409, "El curso no tiene cupos ocupados")
    db.commit()
    return curso
