"""Tests de los endpoints de salud y del CRUD de tareas."""


def test_liveness_responde_alive(client):
    resp = client.get("/health/live")
    assert resp.status_code == 200
    assert resp.json() == {"status": "alive"}


def test_readiness_con_db_disponible(client):
    resp = client.get("/health/ready")
    assert resp.status_code == 200
    assert resp.json() == {"status": "ready"}


def test_lista_vacia_al_arrancar(client):
    resp = client.get("/api/tasks")
    assert resp.status_code == 200
    assert resp.json() == []


def test_crear_tarea_devuelve_201_y_los_datos(client):
    resp = client.post("/api/tasks", json={"title": "primera tarea"})
    assert resp.status_code == 201
    data = resp.json()
    assert data["title"] == "primera tarea"
    assert data["done"] is False
    assert isinstance(data["id"], int)


def test_la_tarea_creada_aparece_en_el_listado(client):
    client.post("/api/tasks", json={"title": "tarea visible"})
    resp = client.get("/api/tasks")
    assert resp.status_code == 200
    titulos = [t["title"] for t in resp.json()]
    assert "tarea visible" in titulos


def test_varias_tareas_se_acumulan(client):
    for i in range(3):
        assert client.post("/api/tasks", json={"title": f"tarea {i}"}).status_code == 201
    assert len(client.get("/api/tasks").json()) == 3


def test_payload_sin_title_devuelve_422(client):
    resp = client.post("/api/tasks", json={})
    assert resp.status_code == 422


def test_payload_con_tipo_incorrecto_devuelve_422(client):
    resp = client.post("/api/tasks", json={"title": 123})
    assert resp.status_code == 422


def test_metrica_de_prometheus_expuesta(client):
    resp = client.get("/metrics")
    assert resp.status_code == 200
    # El instrumentador expone los contadores de requests de FastAPI.
    assert "http_requests_total" in resp.text
