"""Guards the money. Every paid AI call goes through paid_call(), which stops at the limits.

The costs are written to a small file, so they survive a reset of the database.
"""

import asyncio
import json
import time
from collections import defaultdict
from collections.abc import Iterator
from contextlib import contextmanager
from contextvars import ContextVar
from dataclasses import dataclass

from ..config import settings
from ..errors import AppError
from . import models

# US dollars per million tokens (input, output). Checked 30 December 2026.
PRICES = {
    "claude-sonnet-5-6": (2.00, 10.00),
    "claude-haiku-5-5": (0.10, 0.50),
    "gpt-6.1-terra": (1.00, 5.00),
    "gpt-6-luna": (0.10, 0.50),
    "text-embedding-3-large": (0.13, 0.0),
}
SEARCH_USD = 0.01  # one internet search. The text it finds is billed as input tokens

current_user: ContextVar[str] = ContextVar("current_user", default="")  # who the running work is for
_reserved: dict[str, float] = defaultdict(float)  # the highest cost of the calls that run now, for each user


@dataclass
class Usage:
    model: str
    input_tokens: int = 0
    output_tokens: int = 0
    searches: int = 0  # on the internet

    @property
    def cost_usd(self) -> float:
        # An unknown model is priced high on purpose, so the budget still protects us.
        price_in, price_out = (0.0, 0.0) if self.model.startswith("local/") else PRICES.get(self.model, (10, 50))
        tokens = (self.input_tokens * price_in + self.output_tokens * price_out) / 1_000_000
        return tokens + self.searches * SEARCH_USD


@dataclass
class PaidCall:
    usage: Usage | None = None  # set it as soon as the real numbers are known


def _rows() -> list[dict]:
    try:
        lines = settings.ai_ledger_path.read_text(encoding="utf-8").splitlines()
    except FileNotFoundError:
        return []
    return [json.loads(line) for line in lines if line]


def spent() -> float:
    return sum(row["cost_usd"] for row in _rows())


def _daily_limit() -> AppError:
    other = " or use the free model" if models.available(models.FREE) else ""
    return AppError(429, "daily_limit", f"The daily limit for the paid model is reached. Try again tomorrow{other}.")


def _today(user_id: str) -> tuple[float, float]:
    """What everyone, and what this user, has spent since midnight (UTC), with the calls that run now."""
    midnight = time.time() // 86400 * 86400
    rows = [r for r in _rows() if r["at"] >= midnight]
    return (sum(r["cost_usd"] for r in rows) + sum(_reserved.values()),
            sum(r["cost_usd"] for r in rows if r.get("user") == user_id) + _reserved.get(user_id, 0))


def check_daily(user_id: str) -> None:
    """A friendly early "no", before any work starts."""
    everyone, user = _today(user_id)
    if everyone >= settings.daily_cost_limit_usd or user >= settings.daily_cost_per_user_usd:
        raise _daily_limit()


def record(usage: Usage) -> None:
    row = {"at": int(time.time()), "user": current_user.get(), "model": usage.model, "in": usage.input_tokens,
           "out": usage.output_tokens, "searches": usage.searches, "cost_usd": usage.cost_usd}
    with settings.ai_ledger_path.open("a", encoding="utf-8") as f:
        f.write(json.dumps(row) + "\n")


@contextmanager
def paid_call(model: str, most_input: int, most_output: int = 0, most_searches: int = 0) -> Iterator[PaidCall]:
    """Reserves the highest possible cost first, so many calls at once cannot pass a limit together.
    There is no await between the check and the reservation, so no other call can come between them."""
    user_id = current_user.get()
    worst = Usage(model, most_input, most_output, most_searches).cost_usd
    everyone, user = _today(user_id)
    if spent() + sum(_reserved.values()) + worst > settings.ai_budget_usd:
        raise AppError(503, "budget_reached", "The AI spending limit is reached, so answers are paused.")
    if everyone + worst > settings.daily_cost_limit_usd or user + worst > settings.daily_cost_per_user_usd:
        raise _daily_limit()
    _reserved[user_id] += worst
    call = PaidCall()
    try:
        yield call
    except (asyncio.CancelledError, GeneratorExit):
        call.usage = call.usage or Usage(model, most_input)  # stopped early, but the input is billed
        raise
    finally:
        _reserved[user_id] -= worst
        if _reserved[user_id] < 1e-9:
            del _reserved[user_id]
        if call.usage:
            record(call.usage)
