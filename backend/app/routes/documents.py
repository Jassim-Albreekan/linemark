import asyncio
import hashlib
import re
import uuid
from pathlib import PurePosixPath

from fastapi import APIRouter, Request, Response
from starlette.datastructures import UploadFile

from .. import docstore
from ..auth import User
from ..config import settings
from ..errors import AppError
from ..ingestion import extract, worker
from ..ingestion.normalize import display_text
from ..providers import models, spend

router = APIRouter(prefix="/v1")


def _clean_name(name: str | None) -> str:
    """Only for showing. Files are stored under an ID, so a name like "../../x" has no effect."""
    base = PurePosixPath((name or "").replace("\\", "/")).name
    base = " ".join(re.sub(r'[<>:"|?*\n\r\t]', " ", display_text(base)).split())
    stem, dot, end = base.rpartition(".")
    return (f"{stem[:150]}.{end[:10]}" if dot else base[:150]) or "document"


@router.post("/documents", status_code=202)
async def upload(request: Request, uid: User):
    # Read the form only after the token and size checks, so nobody can fill the disk.
    length = request.headers.get("content-length", "")
    if not length.isdigit():
        raise AppError(411, "length_required", "The upload does not say how large it is.")
    too_large = AppError(413, "file_too_large",
                         f"This file is larger than {settings.max_file_bytes // (1024 * 1024)} MB.")
    if int(length) > settings.max_file_bytes + 10_000:  # the form itself needs a few extra bytes
        raise too_large
    if models.default() == models.PAID:
        spend.check_daily(uid)
    async with request.form(max_files=1, max_fields=1) as form:
        file = form.get("file")
        if not isinstance(file, UploadFile):
            raise AppError(400, "invalid_request", "Check these fields: file")
        data = await file.read()
        name = _clean_name(file.filename)
    if len(data) > settings.max_file_bytes:
        raise too_large
    if not data:
        raise AppError(422, "empty_file", docstore.MESSAGES["empty_file"])
    try:
        mime_type, pages = await asyncio.to_thread(extract.check, data)
    except extract.BadFile as e:
        raise AppError(422, e.code, docstore.MESSAGES[e.code]) from None
    document_id = await docstore.add(uid, name, mime_type, pages, hashlib.sha256(data).hexdigest(), data)
    worker.wake()
    return {"documentId": document_id}


@router.get("/documents")
async def documents(uid: User):
    return {"items": await docstore.all_of(uid)}


@router.get("/documents/{document_id}")
async def document(document_id: uuid.UUID, uid: User):
    return await docstore.one(uid, document_id)


@router.delete("/documents/{document_id}", status_code=204)
async def delete(document_id: uuid.UUID, uid: User):
    await docstore.delete(uid, document_id)
    return Response(status_code=204)


@router.get("/chunks/{chunk_id}")
async def chunk(chunk_id: uuid.UUID, uid: User):
    return await docstore.chunk(uid, chunk_id)
