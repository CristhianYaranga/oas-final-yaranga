"""Pruebas mínimas que no necesitan base de datos."""
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app, raise_server_exceptions=False)


def test_health_en_ambas_rutas():
    for ruta in ("/health", "/api/cursos/health"):
        r = client.get(ruta)
        assert r.status_code == 200
        assert r.json()["service"] == "cursos-svc"


def test_endpoint_de_error_devuelve_500():
    assert client.get("/api/cursos/test/error").status_code == 500


def test_area_invalida_devuelve_422():
    r = client.post("/api/cursos", json={"nombre": "Ciclo X", "area": "Arte", "turno": "Mañana",
                                         "docente": "Prof. Y", "precio": 100, "cupos_totales": 10})
    assert r.status_code == 422
