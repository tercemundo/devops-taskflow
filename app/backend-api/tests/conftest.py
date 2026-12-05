"""Fixtures compartidas de los tests del backend.

Los tests NO necesitan MariaDB: se reemplaza la capa de base de datos por
SQLite en memoria. Eso permite que el job de CI corra en segundos y sin
servicios externos, que es justamente lo que se quiere validar en un pipeline
(el test de integración real con MariaDB es otro lab).
"""
import os
import sys
import pytest

# El módulo main.py vive en la raíz del servicio; los tests en tests/.
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# AUDIT_URL vacío = no intentar notificar al audit-worker durante los tests.
os.environ.setdefault("AUDIT_URL", "")


@pytest.fixture(scope="session")
def app_module():
    import main  # noqa: WPS433 (import tardío a propósito)
    return main


@pytest.fixture()
def client(app_module, monkeypatch):
    """Cliente de test con SQLite en memoria en lugar de MariaDB."""
    from sqlalchemy import create_engine
    from sqlalchemy.orm import sessionmaker
    from sqlalchemy.pool import StaticPool
    from fastapi.testclient import TestClient

    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    app_module.Base.metadata.create_all(bind=engine)
    TestingSession = sessionmaker(autocommit=False, autoflush=False, bind=engine)

    def override_get_db():
        db = TestingSession()
        try:
            yield db
        finally:
            db.close()

    app_module.app.dependency_overrides[app_module.get_db] = override_get_db

    with TestClient(app_module.app) as test_client:
        yield test_client

    app_module.app.dependency_overrides.clear()
