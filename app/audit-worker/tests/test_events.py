"""Tests del microservicio de auditoría."""
import os
import sys

import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


@pytest.fixture(scope="session")
def app_module():
    import main  # noqa: WPS433
    return main


@pytest.fixture()
def client(app_module):
    from fastapi.testclient import TestClient
    with TestClient(app_module.app) as test_client:
        yield test_client


def test_health_responde_ok(client):
    resp = client.get("/health/live")
    assert resp.status_code == 200
    assert resp.json() == {"status": "ok"}


def test_recibir_evento_valido(client):
    resp = client.post(
        "/events",
        json={"event": "TASK_CREATED", "task_id": 1, "title": "tarea"},
    )
    assert resp.status_code == 200
    assert resp.json() == {"recorded": True}


def test_evento_sin_campos_devuelve_422(client):
    resp = client.post("/events", json={"event": "TASK_CREATED"})
    assert resp.status_code == 422


def test_task_id_no_numerico_devuelve_422(client):
    resp = client.post(
        "/events",
        json={"event": "TASK_CREATED", "task_id": "uno", "title": "x"},
    )
    assert resp.status_code == 422


def test_el_evento_queda_en_el_log(client, caplog):
    import logging
    with caplog.at_level(logging.INFO):
        client.post(
            "/events",
            json={"event": "TASK_CREATED", "task_id": 42, "title": "auditar"},
        )
    assert any("[AUDIT]" in r.message and "42" in r.message for r in caplog.records)
