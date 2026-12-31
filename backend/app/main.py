"""Starts the server: `uvicorn app.main:app --port 8010`."""

import asyncio
import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI

from . import db, errors
from .generation import runs
from .ingestion import worker
from .routes import chats, documents, health, models

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logging.getLogger("httpx").setLevel(logging.WARNING)


@asynccontextmanager
async def lifespan(_: FastAPI):
    await db.connect()
    jobs = asyncio.create_task(worker.run())
    yield
    jobs.cancel()
    await asyncio.wait([jobs])
    await runs.cancel_all()
    await db.disconnect()


app = FastAPI(title="AIA RAG", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
errors.install(app)
app.include_router(health.router)
app.include_router(chats.router)
app.include_router(documents.router)
app.include_router(models.router)
