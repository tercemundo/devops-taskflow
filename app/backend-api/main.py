import os
import logging
import json
import httpx
from fastapi import FastAPI, HTTPException, Depends
from pydantic import BaseModel
from sqlalchemy import create_engine, Column, Integer, String, Boolean, text
from sqlalchemy.orm import declarative_base, sessionmaker, Session
from prometheus_fastapi_instrumentator import Instrumentator

# Logs estructurados JSON (Deck 05 - Loki)
class JsonFormatter(logging.Formatter):
    def format(self, record):
        log_record = {
            "level": record.levelname,
            "message": record.getMessage(),
            "service": "backend-api"
        }
        return json.dumps(log_record)

handler = logging.StreamHandler()
handler.setFormatter(JsonFormatter())
logger = logging.getLogger("taskflow")
logger.setLevel(logging.INFO)
logger.addHandler(handler)

DB_USER = os.getenv("DB_USER", "taskuser")
DB_PASS = os.getenv("DB_PASS", "taskpass")
DB_HOST = os.getenv("DB_HOST", "mariadb")
DB_NAME = os.getenv("DB_NAME", "taskflow")
AUDIT_URL = os.getenv("AUDIT_URL", "")

DATABASE_URL = f"mysql+pymysql://{DB_USER}:{DB_PASS}@{DB_HOST}:3306/{DB_NAME}"
engine = create_engine(DATABASE_URL, pool_pre_ping=True)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()

class TaskDB(Base):
    __tablename__ = "tasks"
    id = Column(Integer, primary_key=True, index=True)
    title = Column(String(120), nullable=False)
    done = Column(Boolean, default=False)

app = FastAPI(title="TaskFlow API", version="1.0.0")
Instrumentator().instrument(app).expose(app)

# Esquema inicializado por motor de DB. En Kubernetes el pod puede arrancar
# antes que MariaDB: si create_all() falla al arrancar, se reintenta en cada
# request hasta que la DB esté disponible. Sin esto, la tabla 'tasks' nunca se
# creaba y el readiness respondía 200 (SELECT 1 funciona) mientras el CRUD
# daba 500. Se indexa por URL de motor para que los tests (SQLite) y el runtime
# (MariaDB) no se pisen la bandera.
_schema_engines = set()

def ensure_schema(bind=None):
    bind = bind if bind is not None else engine
    key = str(bind.url)
    if key in _schema_engines:
        return
    Base.metadata.create_all(bind=bind)
    _schema_engines.add(key)
    logger.info(f"Tabla tasks verificada en {bind.url.database}")

@app.on_event("startup")
def startup():
    try:
        ensure_schema()
    except Exception as e:
        logger.warning(f"DB no disponible en el arranque; se reintentará: {e}")

def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()

class TaskCreate(BaseModel):
    title: str

@app.get("/health/live")
def liveness():
    return {"status": "alive"}

@app.get("/health/ready")
def readiness(db: Session = Depends(get_db)):
    try:
        db.execute(text("SELECT 1"))
        # El readiness sólo debe dar 200 cuando el esquema está listo: si no,
        # el pod entra al Service y el CRUD falla con "table doesn't exist".
        ensure_schema(db.get_bind())
        return {"status": "ready"}
    except Exception as e:
        logger.error(f"DB no lista: {e}")
        raise HTTPException(status_code=503, detail="Database not ready")

@app.get("/api/tasks")
def list_tasks(db: Session = Depends(get_db)):
    ensure_schema(db.get_bind())
    return db.query(TaskDB).all()

@app.post("/api/tasks", status_code=201)
async def create_task(task: TaskCreate, db: Session = Depends(get_db)):
    ensure_schema(db.get_bind())
    db_task = TaskDB(title=task.title)
    db.add(db_task)
    db.commit()
    db.refresh(db_task)
    logger.info(f"Tarea creada id={db_task.id}")

    # Comunicacion a microservicio 2 (Fase Kubernetes)
    if AUDIT_URL:
        try:
            async with httpx.AsyncClient(timeout=2.0) as client:
                await client.post(f"{AUDIT_URL}/events", json={"event": "TASK_CREATED", "task_id": db_task.id, "title": db_task.title})
        except Exception as e:
            logger.warning(f"No se pudo notificar a audit-worker: {e}")

    return db_task
