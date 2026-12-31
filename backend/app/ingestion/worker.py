"""Processes queued documents inside the server process.

The queue is the documents table. A job is locked for `job_lease_seconds`, and the worker renews the lock
while it works. If the server dies, the lock runs out and the job is taken again. After 3 attempts it fails.
"""

import asyncio
import json
import logging
import uuid

import asyncpg

from .. import db, usage
from ..config import settings
from ..errors import AppError
from ..providers import spend, storage
from ..providers.embeddings import get_embedder
from . import extract
from .normalize import search_text
from .read import read
from .vectors import text_to_embed

log = logging.getLogger("aia")
_wake = asyncio.Event()


def wake() -> None:
    _wake.set()


async def run() -> None:
    """Runs until it is cancelled."""
    while True:
        try:
            get_embedder()  # loads the model at the start, not during the first question
            while job := await _claim():
                await _process(job)
        except Exception as e:  # noqa: BLE001 - for example the database is down: wait and try again
            log.error("document worker: %s", type(e).__name__)
        _wake.clear()
        try:
            await asyncio.wait_for(_wake.wait(), settings.job_poll_seconds)
        except TimeoutError:
            pass


async def _claim() -> asyncpg.Record | None:
    lease = settings.job_lease_seconds
    async with db.pool().acquire() as conn, conn.transaction():
        # Jobs whose server died too often.
        await conn.execute(
            "UPDATE documents SET status = 'failed', error_code = 'processing_failed', locked_at = NULL"
            " WHERE status = 'processing' AND attempts >= $1 AND locked_at < now() - $2 * interval '1 second'",
            settings.job_max_attempts, lease)
        # SKIP LOCKED: two workers never wait for each other and never take the same job.
        # A queued job with locked_at failed before, so it waits a little longer each time.
        return await conn.fetchrow(
            "UPDATE documents SET status = 'processing', attempts = attempts + 1, locked_at = now() WHERE id = ("
            " SELECT id FROM documents WHERE"
            "  (status = 'queued' AND (locked_at IS NULL OR locked_at < now() - attempts * $2 * interval '1 second'))"
            "  OR (status = 'processing' AND locked_at < now() - $1 * interval '1 second')"
            " ORDER BY created_at LIMIT 1 FOR UPDATE SKIP LOCKED) RETURNING *",
            lease, settings.job_retry_seconds)


async def _keep_lock(job: asyncpg.Record) -> None:
    while True:
        await asyncio.sleep(settings.job_lease_seconds / 4)
        try:
            await db.pool().execute("UPDATE documents SET locked_at = now() WHERE id = $1 AND attempts = $2"
                                    " AND status = 'processing'", job["id"], job["attempts"])
        except (asyncpg.PostgresError, asyncpg.InterfaceError, OSError):
            pass  # try again at the next beat


async def _finish(job: asyncpg.Record, status: str, error_code: str | None) -> None:
    # "attempts" works as a ticket: if another worker took the job meanwhile, this changes nothing.
    await db.pool().execute(
        "UPDATE documents SET status = $3, error_code = $4, locked_at = now()"
        " WHERE id = $1 AND attempts = $2 AND status = 'processing'",
        job["id"], job["attempts"], status, error_code)


async def _process(job: asyncpg.Record) -> None:
    heartbeat = asyncio.create_task(_keep_lock(job))
    try:
        await ingest(job, await asyncio.to_thread(storage.get, job["storage_key"]))
        log.info("document %s ready", job["id"])
    except extract.BadFile as e:
        await _finish(job, "failed", e.code)
        log.info("document %s failed: %s", job["id"], e.code)
    except asyncio.CancelledError:
        # The server is stopping. Give the job back, so it continues right after the restart.
        await db.pool().execute(
            "UPDATE documents SET status = 'queued', attempts = attempts - 1, locked_at = NULL"
            " WHERE id = $1 AND attempts = $2 AND status = 'processing'", job["id"], job["attempts"])
        raise
    except Exception as e:  # noqa: BLE001 - a network or AI problem: try again later
        if isinstance(e, AppError) and e.code in ("daily_limit", "budget_reached"):
            await _finish(job, "failed", e.code)  # trying again in a few seconds would not help
            log.info("document %s failed: %s", job["id"], e.code)
            return
        last = job["attempts"] >= settings.job_max_attempts
        log.error("document %s attempt %s: %s", job["id"], job["attempts"], type(e).__name__)
        await _finish(job, "failed" if last else "queued", "processing_failed" if last else None)
    finally:
        heartbeat.cancel()


async def ingest(job: asyncpg.Record, data: bytes) -> None:
    spend.current_user.set(job["user_id"])
    chunks, page_count = await read(data)
    embedder = get_embedder()
    vectors, used = await embedder.embed([text_to_embed(job["file_name"], c.heading, c.content) for c in chunks])
    await usage.add(job["user_id"], "embedding", used)
    rows = [
        (uuid.uuid4(), job["id"], job["user_id"], i, min(filter(None, c.pages), default=None), max(filter(None, c.pages), default=None),
         c.pages if any(c.pages) else None, c.heading, c.lang, c.content, search_text(c.content))
        for i, c in enumerate(chunks)
    ]
    async with db.pool().acquire() as conn, conn.transaction():
        mine = await conn.execute(
            "UPDATE documents SET status = 'ready', error_code = NULL, page_count = $3"
            " WHERE id = $1 AND attempts = $2 AND status = 'processing'",
            job["id"], job["attempts"], page_count)
        if mine != "UPDATE 1":
            return  # deleted, or taken by another worker
        await conn.execute("DELETE FROM chunks WHERE document_id = $1", job["id"])
        await conn.executemany(
            "INSERT INTO chunks (id, document_id, user_id, chunk_index, page_start, page_end, line_pages, heading, lang,"
            " content, search_text)"
            " VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)", rows, timeout=300)  # thousands take a while
        await conn.executemany(
            "INSERT INTO chunk_vectors VALUES ($1, $2, $3::text::vector)",
            [(row[0], embedder.model, json.dumps(v)) for row, v in zip(rows, vectors, strict=True)], timeout=300)
