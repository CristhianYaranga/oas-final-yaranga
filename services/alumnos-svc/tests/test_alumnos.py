"""Pruebas mínimas que no necesitan base de datos (TestClient sin 'with' no ejecuta el lifespan)."""
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_health_en_ambas_rutas():
    for ruta in ("/health", "/api/alumnos/health"):
        r = client.get(ruta)
        assert r.status_code == 200
        assert r.json()["service"] == "alumnos-svc"
        assert "version" in r.json()


def test_dni_invalido_devuelve_422():
    r = client.post("/api/alumnos", json={"nombres": "Ana Pérez", "dni": "123"})
    assert r.status_code == 422
