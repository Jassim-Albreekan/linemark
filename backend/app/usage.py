"""Question limits and the usage records behind them."""

from . import db
from .config import settings
from .errors import AppError
from .providers import models, spend
from .providers.spend import Usage


async def take_question(user_id: str, model: str) -> None:
    """Counts one question, or raises when the user or the whole server is over its limit."""
    if model == models.PAID:
        spend.check_daily(user_id)
    async with db.pool().acquire() as conn, conn.transaction():
        # One at a time per user, so several questions at once cannot slip past the limit.
        await conn.execute("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", user_id)
        asked = await conn.fetchval(
            "SELECT count(*) FROM ai_usage WHERE user_id = $1 AND kind = 'question'"
            " AND created_at > now() - interval '1 hour'",
            user_id,
        )
        if asked >= settings.questions_per_hour:
            raise AppError(429, "hourly_limit",
                           f"You can ask {settings.questions_per_hour} questions per hour. Try again later.")
        await conn.execute("INSERT INTO ai_usage (user_id, kind) VALUES ($1, 'question')", user_id)


async def add(user_id: str, kind: str, usage: Usage | None) -> None:
    if usage:
        await db.pool().execute(
            "INSERT INTO ai_usage (user_id, kind, model, input_tokens, output_tokens, cost_usd)"
            " VALUES ($1, $2, $3, $4, $5, $6)",
            user_id, kind, usage.model, usage.input_tokens, usage.output_tokens, usage.cost_usd,
        )
