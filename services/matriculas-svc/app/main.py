"""matriculas-svc: crea, lista y anula matrículas coordinando alumnos-svc y cursos-svc por HTTP."""
import logging
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from decimal import Decimal
from typing import Annotated, Literal

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, ConfigDict, Field, PlainSerializer
from sqlalchemy import DateTime, Index, Numeric, String, func, select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Mapped, Session, mapped_column

from . import clientes
from .config import settings
from .db import Base, get_db, init_db

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
SERVICIO = "matriculas-svc"
PREFIJO = "/api/matriculas"
# Mensaje visible en la respuesta: cámbialo para demostrar el pipeline de CI/CD
MENSAJE_MATRICULA = "¡Matrícula confirmada! Tu vacante en PreU Cumbre está asegurada. Revisa tu horario en la pestaña Cursos."


# ---------- Modelo (tabla matriculas.matriculas) ----------
class Matricula(Base):
    __tablename__ = "matriculas"
    __table_args__ = (
        # Un alumno no puede tener dos matrículas ACTIVAS en el mismo curso
        Index("ux_matricula_activa", "alumno_id", "curso_id", unique=True,
              postgresql_where=text("estado = 'ACTIVA'")),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    # Referencias lógicas a otros servicios: SIN FK entre esquemas
    alumno_id: Mapped[int] = mapped_column(index=True)
    curso_id: Mapped[int] = mapped_column(index=True)
    monto: Mapped[Decimal] = mapped_column(Numeric(10, 2))
    estado: Mapped[str] = mapped_column(String(10), default="ACTIVA")
    creado_en: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    anulado_en: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


# ---------- Esquemas Pydantic ----------
Monto = Annotated[Decimal, PlainSerializer(float, return_type=float, when_used="json")]


class MatriculaCrear(BaseModel):
    alumno_id: int = Field(gt=0)
    curso_id: int = Field(gt=0)


class MatriculaOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    alumno_id: int
    curso_id: int
    monto: Monto
    estado: Literal["ACTIVA", "ANULADA"]
    creado_en: datetime
    anulado_en: datetime | None = None


class MatriculaCreada(MatriculaOut):
    mensaje: str


# ---------- Aplicación ----------
@asynccontextmanager
async def lifespan(_: FastAPI):
    init_db()
    yield


app = FastAPI(title="matriculas-svc", version=settings.app_version, lifespan=lifespan,
              docs_url=f"{PREFIJO}/docs", openapi_url=f"{PREFIJO}/openapi.json")


@app.get("/health")
@app.get(f"{PREFIJO}/health")
def health():
    return {"status": "ok", "service": SERVICIO, "version": settings.app_version}


@app.get(PREFIJO, response_model=list[MatriculaOut])
def listar(alumno_id: int | None = Query(default=None, gt=0),
           curso_id: int | None = Query(default=None, gt=0),
           db: Session = Depends(get_db)):
    """Lista matrículas; con ?alumno_id= devuelve el historial de un alumno."""
    stmt = select(Matricula).order_by(Matricula.id.desc())
    if alumno_id:
        stmt = stmt.where(Matricula.alumno_id == alumno_id)
    if curso_id:
        stmt = stmt.where(Matricula.curso_id == curso_id)
    return db.scalars(stmt).all()


@app.get(PREFIJO + "/{matricula_id}", response_model=MatriculaOut)
def obtener(matricula_id: int, db: Session = Depends(get_db)):
    m = db.get(Matricula, matricula_id)
    if m is None:
        raise HTTPException(404, "Matrícula no encontrada")
    return m


@app.post(PREFIJO, response_model=MatriculaCreada, status_code=201)
def crear(datos: MatriculaCrear, db: Session = Depends(get_db)):
    # 1) El alumno debe existir (REST -> alumnos-svc)
    clientes.obtener_alumno(datos.alumno_id)

    # 2) No duplicar: chequeo previo para no reservar un cupo en vano
    duplicada = db.scalar(select(Matricula.id).where(
        Matricula.alumno_id == datos.alumno_id,
        Matricula.curso_id == datos.curso_id,
        Matricula.estado == "ACTIVA"))
    if duplicada:
        raise HTTPException(409, "El alumno ya está matriculado en este curso")

    # 3) Reservar cupo de forma atómica (REST -> cursos-svc). 409 "Sin vacantes" si está lleno
    curso = clientes.reservar_cupo(datos.curso_id)

    # 4) Guardar la matrícula con el precio del curso; si falla, se devuelve el cupo (compensación)
    m = Matricula(alumno_id=datos.alumno_id, curso_id=datos.curso_id,
                  monto=Decimal(str(curso["precio"])), estado="ACTIVA")
    try:
        db.add(m)
        db.commit()
    except IntegrityError:
        # Carrera: otra petición matriculó al mismo alumno en el mismo curso
        db.rollback()
        clientes.liberar_cupo_seguro(datos.curso_id)
        raise HTTPException(409, "El alumno ya está matriculado en este curso")
    except Exception:
        db.rollback()
        clientes.liberar_cupo_seguro(datos.curso_id)
        raise
    db.refresh(m)
    return MatriculaCreada.model_validate({**MatriculaOut.model_validate(m).model_dump(),
                                           "mensaje": MENSAJE_MATRICULA})


@app.post(PREFIJO + "/{matricula_id}/anular", response_model=MatriculaOut)
def anular(matricula_id: int, db: Session = Depends(get_db)):
    # Bloquea la fila para evitar que dos anulaciones simultáneas liberen dos cupos
    m = db.get(Matricula, matricula_id, with_for_update=True)
    if m is None:
        raise HTTPException(404, "Matrícula no encontrada")
    if m.estado == "ANULADA":
        raise HTTPException(409, "La matrícula ya está anulada")
    m.estado = "ANULADA"
    m.anulado_en = datetime.now(timezone.utc)
    db.flush()
    # Devuelve el cupo (REST -> cursos-svc). Si falla, la sesión se cierra sin commit (rollback) y se responde 503
    clientes.liberar_cupo(m.curso_id)
    db.commit()
    return m
