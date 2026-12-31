"""Turns text into vectors of 1024 numbers. Vectors of different models cannot be compared, so every
vector remembers its model and the search only looks at vectors of the chosen one."""

import asyncio
import hashlib
import math
import re
from functools import lru_cache
from typing import Protocol

import openai

from ..config import settings
from ..errors import AppError
from ..ingestion.normalize import search_text
from . import models, spend
from .spend import Usage

DIMENSIONS = 1024
BATCH = 64


class Embedder(Protocol):
    model: str
    min_similarity: float  # every model has its own scale, so the threshold belongs to the model

    async def embed(self, texts: list[str]) -> tuple[list[list[float]], Usage]: ...


def openai_error(e: openai.APIError) -> AppError:
    if isinstance(e, openai.AuthenticationError | openai.PermissionDeniedError):
        return AppError(503, "ai_not_configured", "The AI service is not set up on the server.")
    error = error_for(e.code, e.type)
    busy = isinstance(e, openai.RateLimitError) and error.code == "ai_unavailable"
    return error_for("rate_limit_exceeded") if busy else error


def error_for(code: str | None, kind: str | None = None) -> AppError:
    """OpenAI's error code in our words. Inside a stream there is only the code, no HTTP status."""
    code = code or ""
    if "insufficient_quota" in (code, kind) or code == "credit_balance_exhausted" \
            or code.endswith(("_spend_limit_exceeded", "_usage_limit_exceeded")):
        return AppError(503, "ai_no_credit", "The paid AI account has no credit left. Use the free model.")
    if code in ("rate_limit_exceeded", "slow_down"):
        return AppError(503, "ai_busy", "The AI service is busy. Try again in a minute.")
    return AppError(503, "ai_unavailable", "The AI service is not available right now. Try again.")


class OpenAIEmbedder:
    min_similarity = 0.0  # not measured yet, so the answer model alone decides what is not covered

    def __init__(self):
        if not settings.openai_api_key:
            raise AppError(503, "ai_not_configured", "The AI service is not set up on the server.")
        self.model = settings.openai_embedding_model
        self.client = openai.AsyncOpenAI(api_key=settings.openai_api_key, timeout=60, max_retries=4)

    async def embed(self, texts):
        vectors, used = [], 0
        for i in range(0, len(texts), BATCH):
            batch = texts[i:i + BATCH]
            with spend.paid_call(self.model, sum(map(len, batch))) as call:  # never more tokens than letters
                try:
                    r = await self.client.embeddings.create(model=self.model, input=batch, dimensions=DIMENSIONS)
                except openai.APIError as e:
                    raise openai_error(e) from e
                call.usage = Usage(self.model, r.usage.total_tokens)
            used += r.usage.total_tokens
            vectors += [d.embedding for d in sorted(r.data, key=lambda d: d.index)]
        return vectors, Usage(self.model, used)


class BGEEmbedder:
    """BAAI/bge-m3 on this computer: free, and nothing leaves the machine. Needs: uv sync --group local"""

    model = "local/bge-m3"
    # Tuning questions: with an answer 0.51 or more, without one 0.41 to 0.55. The model judges the rest.
    min_similarity = 0.45

    def __init__(self):
        import torch
        from sentence_transformers import SentenceTransformer

        gpu = torch.cuda.is_available()
        self._model = SentenceTransformer(
            "BAAI/bge-m3", revision="5617a9f61b028005a4858fdac845db406aefb181",
            device="cuda" if gpu else "cpu", model_kwargs={"dtype": torch.float16} if gpu else {})
        self._model.max_seq_length = 1024
        self._one_at_a_time = asyncio.Lock()

    async def embed(self, texts):
        async with self._one_at_a_time:
            vectors = await asyncio.to_thread(self._model.encode, texts, batch_size=16, normalize_embeddings=True)
        return [v.tolist() for v in vectors], Usage(self.model)


class FakeEmbedder:
    """Counts words, so texts that share words are close. Free and always the same. For tests only."""

    min_similarity = 0.0

    def __init__(self, model: str = "local/fake"):
        self.model = model
        self.failures = 0  # the next calls that fail
        self.delay = 0.0

    async def embed(self, texts):
        await asyncio.sleep(self.delay)
        if self.failures:
            self.failures -= 1
            raise AppError(503, "ai_unavailable", "The AI service is not available right now. Try again.")
        vectors = []
        for text in texts:
            v = [0.0] * DIMENSIONS
            for word in re.findall(r"\w+", search_text(text).lower()):
                v[int(hashlib.md5(word.encode()).hexdigest(), 16) % DIMENSIONS] += 1
            length = math.sqrt(sum(x * x for x in v)) or 1
            vectors.append([x / length for x in v] if any(v) else [1.0] + v[1:])
        return vectors, Usage(self.model, len(texts))


def get_embedder(model: str | None = None) -> Embedder:
    """`model` is "free", "paid" or None for the default."""
    return _load(model or models.default())


@lru_cache
def _load(model: str) -> Embedder:
    """The first call loads the model. For the local one that takes 10 to 20 seconds."""
    name = settings.free_embedder if model == models.FREE else settings.paid_embedder
    if name == "fake":
        return FakeEmbedder("local/fake" if model == models.FREE else "local/fake-paid")
    return {"openai": OpenAIEmbedder, "bge": BGEEmbedder}[name]()
