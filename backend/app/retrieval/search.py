"""Finds the passages that fit a question: by meaning (vectors) and by words (keywords), then merges both."""

import json
import re
import uuid
from dataclasses import dataclass

from .. import db
from ..config import settings
from ..ingestion import vectors
from ..ingestion.normalize import search_text
from ..providers.embeddings import get_embedder
from ..providers.spend import Usage
from . import rerank
from .fusion import fuse


@dataclass
class Hit:
    chunk_id: str
    document_id: str
    document_name: str
    heading: str | None
    content: str
    line_pages: list[int] | None
    similarity: float  # 1 = same meaning, 0 = unrelated


# PostgreSQL has no Arabic stop words, so "في" or "ما" would match nearly every passage.
_ARABIC_STOP_WORDS = frozenset(search_text(
    "في من على إلى الى عن مع هل ما ماذا متى أين كيف كم لماذا أي أية هو هي هم هذا هذه ذلك تلك التي الذي الذين أن إن"
    " أو ثم لا لم لن قد كان كانت يكون تكون كل بعد قبل عند عندما إذا بين حتى و ف ب ل يا نعم هناك أنا نحن لي لنا"
    " يمكن يمكنني يجب ولا وما وهل ومن وفي به بها له لها فيه فيها منه منها عليه عليها").split())

# The one filter for every search: the user's own, finished documents, with vectors of the chosen model.
# $1 = user ID, $2 = documents chosen for the chat (NULL = all), $3 = embedding model.
_MINE = """
    FROM chunks c JOIN documents d ON d.id = c.document_id JOIN chunk_vectors v ON v.chunk_id = c.id
    WHERE c.user_id = $1 AND d.user_id = $1 AND d.status = 'ready'
      AND ($2::uuid[] IS NULL OR c.document_id = ANY($2)) AND v.model = $3
"""

_VECTOR = f"SELECT c.id {_MINE} ORDER BY v.embedding <=> $4::text::vector LIMIT $5"

# The words are joined with OR. PostgreSQL's own functions use AND, and a whole question would match nothing.
_KEYWORD = f"""
    WITH q AS (
        SELECT lang, (SELECT string_agg(quote_literal(lexeme), ' | ')::tsquery
                      FROM unnest(to_tsvector(config::regconfig, $4))) AS words
        FROM (VALUES ('ar', 'arabic'), ('en', 'english'), ('other', 'simple')) AS l(lang, config))
    SELECT c.id {_MINE.replace("WHERE", "JOIN q ON q.lang = c.lang WHERE")} AND c.tsv @@ q.words
    ORDER BY ts_rank(c.tsv, q.words) DESC, d.sha256, c.chunk_index LIMIT $5"""

_LOAD = f"""
    SELECT c.id, c.document_id, d.file_name, c.heading, c.content, c.line_pages,
           1 - (v.embedding <=> $4::text::vector) AS similarity
    {_MINE} AND c.id = ANY($5)"""


def keyword_question(question: str) -> str:
    words = re.findall(r"[^\s\\]+", search_text(question).replace("\\", " "))
    return " ".join(w for w in words if w.strip("؟?!.,،؛:\"'()«»") not in _ARABIC_STOP_WORDS)


def _ids(document_ids: list[str] | None) -> list[uuid.UUID] | None:
    """The chat record can be written by the app, so do not trust that these are IDs."""
    if not document_ids:
        return None
    out = []
    for value in document_ids[:settings.max_documents_per_user]:
        try:
            out.append(uuid.UUID(str(value)))
        except ValueError:
            pass
    return out


def covered(hits: list[Hit], model: str | None = None) -> bool:
    """False when even the best passage has little to do with the question."""
    limit = get_embedder(model).min_similarity if settings.min_similarity is None else settings.min_similarity
    return bool(hits) and max(h.similarity for h in hits) >= limit


async def has_documents(user_id: str, document_ids: list[str] | None) -> bool:
    return await db.pool().fetchval(
        "SELECT EXISTS (SELECT 1 FROM documents d WHERE d.user_id = $1 AND d.status = 'ready'"
        " AND ($2::uuid[] IS NULL OR d.id = ANY($2)))", user_id, _ids(document_ids))


async def search(
    user_id: str, question: str, document_ids: list[str] | None = None, model: str | None = None,
) -> tuple[list[Hit], Usage]:
    """`model` is "free", "paid" or None for the default."""
    embedder = get_embedder(model)
    await vectors.fill(user_id, _ids(document_ids), embedder)
    [vector], used = await embedder.embed([question])
    mine = (user_id, _ids(document_ids), embedder.model)
    vector_text = json.dumps(vector)
    rankings = []
    async with db.pool().acquire() as conn:
        if settings.search_mode in ("hybrid", "vector"):
            rows = await conn.fetch(_VECTOR, *mine, vector_text, settings.candidates)
            rankings.append([r["id"] for r in rows])
        if settings.search_mode in ("hybrid", "keyword"):
            rows = await conn.fetch(_KEYWORD, *mine, keyword_question(question), settings.candidates)
            rankings.append([r["id"] for r in rows])
        best = fuse(rankings)[:settings.candidates if settings.rerank else settings.top_k]
        rows = {r["id"]: r for r in await conn.fetch(_LOAD, *mine, vector_text, best)}
    hits = [
        Hit(str(r["id"]), str(r["document_id"]), r["file_name"], r["heading"], r["content"], r["line_pages"],
            r["similarity"])
        for r in (rows[i] for i in best if i in rows)
    ]
    if settings.rerank and hits:
        positions = await rerank.order(question, [h.content for h in hits])
        hits = [hits[i] for i in positions][:settings.top_k]
    return hits, used
