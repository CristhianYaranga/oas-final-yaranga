"""Pruebas mínimas que no necesitan base de datos ni los otros servicios."""
import os

# Puerto cerrado: simula que alumnos-svc / cursos-svc no responden
os.environ["ALUMNOS_URL"] = "http://127.0.0.1:9"
os.environ["CURSOS_URL"] = "http://127.0.0.1:9"
os.environ["HTTP_TIMEOUT"] = "1"

from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402

client = TestClient(app)


def test_health_en_ambas_rutas():
    for ruta in ("/health", "/api/matriculas/health"):
        r = client.get(ruta)
        assert r.status_code == 200
        assert r.json()["service"] == "matriculas-svc"


def test_servicio_caido_devuelve_503():
    r = client.post("/api/matriculas", json={"alumno_id": 1, "curso_id": 1})
    assert r.status_code == 503


def test_ids_invalidos_devuelven_422():
    assert client.post("/api/matriculas", json={"alumno_id": 0, "curso_id": "x"}).status_code == 422
