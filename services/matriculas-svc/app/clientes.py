"""Clientes HTTP hacia alumnos-svc y cursos-svc.

Las URL vienen de ALUMNOS_URL / CURSOS_URL y apuntan al Service de Kubernetes
(o al nombre del contenedor en Docker Compose). Todas las llamadas usan un timeout:
si el otro servicio no responde, devolvemos 503 en lugar de quedarnos colgados.
"""
import logging

import httpx
from fastapi import HTTPException

from .config import settings

log = logging.getLogger("clientes")
_http = httpx.Client(timeout=httpx.Timeout(settings.http_timeout))


def _llamar(metodo: str, url: str, servicio: str) -> httpx.Response:
    try:
        return _http.request(metodo, url)
    except httpx.HTTPError as exc:
        log.error("%s no responde (%s %s): %s", servicio, metodo, url, exc.__class__.__name__)
        raise HTTPException(503, f"{servicio} no disponible, intenta nuevamente")


def obtener_alumno(alumno_id: int) -> dict:
    r = _llamar("GET", f"{settings.alumnos_url}/api/alumnos/{alumno_id}", "alumnos-svc")
    if r.status_code == 404:
        raise HTTPException(404, "Alumno no encontrado")
    if r.status_code != 200:
        raise HTTPException(503, f"alumnos-svc respondió {r.status_code}")
    return r.json()


def reservar_cupo(curso_id: int) -> dict:
    r = _llamar("POST", f"{settings.cursos_url}/api/cursos/{curso_id}/reservar-cupo", "cursos-svc")
    if r.status_code == 404:
        raise HTTPException(404, "Curso no encontrado")
    if r.status_code == 409:
        raise HTTPException(409, "Sin vacantes")
    if r.status_code != 200:
        raise HTTPException(503, f"cursos-svc respondió {r.status_code}")
    return r.json()


def liberar_cupo(curso_id: int) -> None:
    r = _llamar("POST", f"{settings.cursos_url}/api/cursos/{curso_id}/liberar-cupo", "cursos-svc")
    # 409 = ya no había cupos ocupados: no hay nada que devolver, se acepta
    if r.status_code not in (200, 409):
        raise HTTPException(503, f"cursos-svc respondió {r.status_code} al liberar el cupo")


def liberar_cupo_seguro(curso_id: int) -> None:
    """Compensación: intenta devolver el cupo y solo registra el error si falla."""
    try:
        liberar_cupo(curso_id)
    except HTTPException as exc:
        log.error("No se pudo liberar el cupo del curso %s: %s", curso_id, exc.detail)
