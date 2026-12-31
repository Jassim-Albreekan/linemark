"""Optional second look: a model reads the question and each passage together. Slower, sometimes better.
Off by default; docs/DECISIONS.md has the measurements. Needs: uv sync --group local"""

import asyncio
from functools import lru_cache

_one_at_a_time = asyncio.Lock()


@lru_cache
def _model():
    import torch
    from sentence_transformers import CrossEncoder

    gpu = torch.cuda.is_available()
    return CrossEncoder("BAAI/bge-reranker-v2-m3", revision="953dc6f6f85a1b2dbfca4c34a2796e7dde08d41e",
                        device="cuda" if gpu else "cpu", max_length=1024,
                        model_kwargs={"dtype": torch.float16} if gpu else {})


async def order(question: str, passages: list[str]) -> list[int]:
    """The positions of the passages, best first."""
    async with _one_at_a_time:
        scores = await asyncio.to_thread(lambda: _model().predict([(question, p) for p in passages], batch_size=16))
    return sorted(range(len(passages)), key=lambda i: -scores[i])
