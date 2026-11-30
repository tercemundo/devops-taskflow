from fastapi import FastAPI
from pydantic import BaseModel
import logging

logging.basicConfig(level=logging.INFO)
app = FastAPI(title="Audit Microservice")

class AuditEvent(BaseModel):
    event: str
    task_id: int
    title: str

@app.get("/health/live")
def health():
    return {"status": "ok"}

@app.post("/events")
def receive_event(payload: AuditEvent):
    logging.info(f"[AUDIT] {payload.event} -> Task #{payload.task_id}: {payload.title}")
    return {"recorded": True}
