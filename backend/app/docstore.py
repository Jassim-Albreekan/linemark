"""Every query on documents and chunks lives here or in retrieval/search.py, and each one filters by user."""

import logging
import uuid
from datetime import datetime

import asyncpg

from . import db
from .config import settings
from .errors import AppError
from .providers import storage

log = logging.getLogger("aia")

MESSAGES = {
    "scanned": "This looks like a scanned file, which is not supported yet.",
    "password_protected": "This file has a password. Remove it and upload the file again.",
    "unreadable_file": "This file is damaged or is not a real PDF or Word file.",
    "unsupported_type": "This file type is not supported. Use PDF, Word (.docx), or a UTF-8 text file.",
    "too_many_pages": f"This file has more than {settings.max_pages} pages.",
    "too_long": "This file has too much text.",
    "empty_file": "There is no text in this file.",
    "daily_limit": "The daily limit of this service is reached. Upload the file again tomorrow.",
    "budget_reached": "The AI spending limit is reached, so new files are paused.",
    "processing_failed": "The file could not be processed. Upload it again to retry.",
}


def as_json(row: asyncpg.Record) -> dict:
    created: datetime = row["created_at"]
    code = row["error_code"]
    return {
        "id": str(row["id"]), "fileName": row["file_name"], "mimeType": row["mime_type"], "status": row["status"],
        "pageCount": row["page_count"], "errorCode": code,
        "errorMessage": MESSAGES.get(code, MESSAGES["processing_failed"]) if code else None,
        "createdAt": created.isoformat(),
    }


async def add(user_id: str, file_name: str, mime_type: str, page_count: int | None, sha256: str, data: bytes) -> str:
    """Saves an upload and queues it. The same file again returns the existing document."""
    key = str(uuid.uuid4())
    kept = False
    storage.put(key, data)  # before the row, so the worker always finds the file
    try:
        async with db.pool().acquire() as conn, conn.transaction():
            # One upload at a time per user, so the limit and the duplicate check cannot be raced.
            await conn.execute("SELECT pg_advisory_xact_lock(hashtextextended($1, 1))", user_id)
            same = await conn.fetchrow("SELECT * FROM documents WHERE user_id = $1 AND sha256 = $2", user_id, sha256)
            if same:
                if same["status"] == "failed":
                    await conn.execute(
                        "UPDATE documents SET status = 'queued', attempts = 0, error_code = NULL, locked_at = NULL"
                        " WHERE id = $1 AND user_id = $2", same["id"], user_id)
                return str(same["id"])
            count = await conn.fetchval("SELECT count(*) FROM documents WHERE user_id = $1", user_id)
            if count >= settings.max_documents_per_user:
                raise AppError(409, "too_many_documents",
                               f"You can have {settings.max_documents_per_user} documents. Delete one first.")
            new = await conn.fetchval(
                "INSERT INTO documents (user_id, file_name, mime_type, storage_key, sha256, page_count)"
                " VALUES ($1, $2, $3, $4, $5, $6) RETURNING id",
                user_id, file_name, mime_type, key, sha256, page_count)
        kept = True
        return str(new)
    finally:
        if not kept:
            storage.delete(key)


async def all_of(user_id: str) -> list[dict]:
    rows = await db.pool().fetch("SELECT * FROM documents WHERE user_id = $1 ORDER BY created_at DESC, id", user_id)
    return [as_json(r) for r in rows]


async def one(user_id: str, document_id: uuid.UUID) -> dict:
    row = await db.pool().fetchrow("SELECT * FROM documents WHERE id = $1 AND user_id = $2", document_id, user_id)
    if not row:
        raise AppError(404, "not_found", "This document does not exist any more.")
    return as_json(row)


async def delete(user_id: str, document_id: uuid.UUID) -> None:
    key = await db.pool().fetchval(
        "SELECT storage_key FROM documents WHERE id = $1 AND user_id = $2", document_id, user_id)
    if not key:
        raise AppError(404, "not_found", "This document does not exist any more.")
    # The file first: if something fails in between, the user still sees the document and can delete it again.
    storage.delete(key)
    await db.pool().execute("DELETE FROM documents WHERE id = $1 AND user_id = $2", document_id, user_id)


async def chunk(user_id: str, chunk_id: uuid.UUID) -> dict:
    row = await db.pool().fetchrow(
        "SELECT content, heading FROM chunks WHERE id = $1 AND user_id = $2", chunk_id, user_id)
    if not row:
        raise AppError(404, "not_found", "This passage does not exist any more.")
    return dict(row)
