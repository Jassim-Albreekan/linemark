import asyncio

from fastapi import APIRouter
from fastapi.responses import JSONResponse

from .. import db

router = APIRouter()


@router.get("/health")
async def health():
    try:
        await asyncio.wait_for(db.pool().fetchval("SELECT 1"), timeout=6)
        return {"status": "ok", "database": "ok"}
    except Exception:  # noqa: BLE001 - any failure means the database is not usable
        return JSONResponse({"status": "error", "database": "unavailable"}, status_code=503)
