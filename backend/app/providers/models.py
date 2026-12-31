"""The two choices a user has: a free model, or a paid one. Each choice covers both jobs, search and answers."""

from ..config import settings
from ..errors import AppError

FREE, PAID = "free", "paid"


def available(model: str) -> bool:
    if model == FREE:
        return bool(settings.free_llm and settings.free_embedder)
    keys = {"openai": settings.openai_api_key, "anthropic": settings.anthropic_api_key, "fake": "none needed"}
    return bool(keys[settings.paid_llm] and keys[settings.paid_embedder])


def default() -> str:
    """Never the paid one, unless the server has nothing else."""
    return FREE if available(FREE) else PAID


def choose(model: str | None) -> str:
    model = model or default()
    if not available(model):
        raise AppError(503, "ai_not_configured", "This model is not set up on the server. Choose the other one.")
    return model


def listing() -> list[dict]:
    web = settings.paid_llm == "openai" and settings.paid_web_search
    return [
        {"id": FREE, "name": settings.free_name, "free": True, "available": available(FREE),
         "note": "Runs on our own computer. Your text is not sent to an AI company."},
        {"id": PAID, "name": settings.paid_name, "free": False, "available": available(PAID),
         "note": ("Can also search the internet. " if web else "")
         + f"Your questions and document text are sent to {settings.paid_company}."},
    ]
