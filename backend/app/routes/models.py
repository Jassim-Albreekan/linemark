from fastapi import APIRouter

from ..auth import User
from ..providers import models

router = APIRouter(prefix="/v1")


@router.get("/models")
async def list_models(_: User):
    return {"items": models.listing(), "default": models.default()}
