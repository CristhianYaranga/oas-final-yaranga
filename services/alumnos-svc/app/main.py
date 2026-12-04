"""alumnos-svc: registro y consulta de alumnos de PreU Cumbre."""
import logging
from contextlib import asynccontextmanager
from datetime import datetime

from fastapi import Depends, FastAPI, HTTPException
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import DateTime, String, func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Mapped, Session, mapped_column

from .config import settings
from .db import Base, get_db, init_db

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
SERVICIO = "alumnos-svc"
PREFIJO = "/api/alumnos"


# ---------- Modelo (tabla alumnos.alumnos) ----------
class Alumno(Base):
    __tablename__ = "alumnos"

    id: Mapped[int] = mapped_column(primary_key=True)
    nombres: Mapped[str] = mapped_column(String(120))
    dni: Mapped[str] = mapped_column(String(8), unique=True)
    telefono: Mapped[str | None] = mapped_column(String(20))
    email: Mapped[str | None] = mapped_column(String(120))
    carrera_objetivo: Mapped[str | None] = mapped_column(String(120))
    creado_en: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


# ---------- Esquemas Pydantic ----------
class AlumnoCrear(BaseModel):
    nombres: str = Field(min_length=2, max_length=120)
    dni: str = Field(pattern=r"^\d{8}$", description="DNI peruano de 8 dígitos")
    telefono: str | None = Field(default=None, pattern=r"^\+?\d{6,15}$")
    email: str | None = Field(default=None, max_length=120, pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
    carrera_objetivo: str | None = Field(default=None, max_length=120)

    @field_validator("telefono", "email", "carrera_objetivo", mode="before")
    @classmethod
    def vacio_a_none(cls, v):
        # El formulario envía "" en los campos opcionales vacíos
        return None if isinstance(v, str) and not v.strip() else v


class AlumnoOut(AlumnoCrear):
    model_config = ConfigDict(from_attributes=True)
    id: int
    creado_en: datetime


# ---------- Aplicación ----------
@asynccontextmanager
async def lifespan(_: FastAPI):
    init_db()
    yield


app = FastAPI(title="alumnos-svc", version=settings.app_version, lifespan=lifespan,
              docs_url=f"{PREFIJO}/docs", openapi_url=f"{PREFIJO}/openapi.json")


@app.get("/health")
@app.get(f"{PREFIJO}/health")
def health():
    return {"status": "ok", "service": SERVICIO, "version": settings.app_version}


@app.get(PREFIJO, response_model=list[AlumnoOut])
def listar(db: Session = Depends(get_db)):
    return db.scalars(select(Alumno).order_by(Alumno.id)).all()


@app.post(PREFIJO, response_model=AlumnoOut, status_code=201)
def crear(datos: AlumnoCrear, db: Session = Depends(get_db)):
    alumno = Alumno(**datos.model_dump())
    db.add(alumno)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, f"Ya existe un alumno con DNI {datos.dni}")
    db.refresh(alumno)
    return alumno


@app.get(PREFIJO + "/{alumno_id}", response_model=AlumnoOut)
def obtener(alumno_id: int, db: Session = Depends(get_db)):
    alumno = db.get(Alumno, alumno_id)
    if alumno is None:
        raise HTTPException(404, "Alumno no encontrado")
    return alumno
