"""Adds the vectors that a search model still needs.

An upload only gets vectors of the default model. The other model gets its vectors here, with the first question
that uses it. So text goes to a paid service only after the user has chosen it.
"""

import asyncio
import json
import uuid
from weakref import WeakValueDictionary

from .. import db, usage
from ..providers.embeddings import Embedder

_locks: WeakValueDictionary[tuple[str, str], asyncio.Lock] = WeakValueDictionary()

_MISSING = """
    SELECT c.id, d.file_name, c.heading, c.content FROM chunks c JOIN documents d ON d.id = c.document_id
    WHERE c.user_id = $1 AND d.user_id = $1 AND d.status = 'ready'
      AND ($2::uuid[] IS NULL OR c.document_id = ANY($2))
      AND NOT EXISTS (SELECT 1 FROM chunk_vectors v WHERE v.chunk_id = c.id AND v.model = $3)
    ORDER BY c.document_id, c.chunk_index LIMIT 256"""


def text_to_embed(file_name: str, heading: str | None, content: str) -> str:
    """The name and heading help the search but are not part of the passage itself."""
    return "\n".join(filter(None, (file_name, heading, content)))


async def fill(user_id: str, document_ids: list[uuid.UUID] | None, embedder: Embedder) -> None:
    # One at a time per user, so two questions at once do not pay twice for the same text.
    lock = _locks.setdefault((user_id, embedder.model), asyncio.Lock())
    async with lock:
        while rows := await db.pool().fetch(_MISSING, user_id, document_ids, embedder.model):
            vectors, used = await embedder.embed([text_to_embed(*r[1:]) for r in map(tuple, rows)])
            await usage.add(user_id, "embedding", used)
            # Saved after each round, so a stop or an error keeps what is already paid.
            async with db.pool().acquire() as conn:
                await conn.executemany(
                    "INSERT INTO chunk_vectors SELECT id, $2, $3::text::vector FROM chunks WHERE id = $1"
                    " FOR KEY SHARE ON CONFLICT DO NOTHING",  # the document can be deleted meanwhile
                    [(r["id"], embedder.model, json.dumps(v)) for r, v in zip(rows, vectors, strict=True)], timeout=300)
