import asyncio
import json
import time

import pytest

from app.config import settings
from app.errors import AppError
from app.providers import spend
from app.providers.spend import Usage, paid_call


@pytest.fixture(autouse=True)
def ledger(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, "ai_ledger_path", tmp_path / "ledger.jsonl")
    monkeypatch.setattr(settings, "ai_budget_usd", 100)
    monkeypatch.setattr(settings, "daily_cost_limit_usd", 100)
    monkeypatch.setattr(settings, "daily_cost_per_user_usd", 100)
    spend.current_user.set("a")
    return settings.ai_ledger_path


def pay(input_tokens=5000, output_tokens=1000):  # 0.01 + 0.01 dollars
    with paid_call("claude-sonnet-5-6", input_tokens, output_tokens) as call:
        call.usage = Usage("claude-sonnet-5-6", input_tokens, output_tokens)


def refused() -> str:
    with pytest.raises(AppError) as e:
        pay()
    return e.value.code


def test_costs():
    assert spend.spent() == 0
    pay()
    assert spend.spent() == pytest.approx(0.02)
    assert Usage("some-new-model", 1_000_000, 0).cost_usd == 10  # unknown models are never free
    assert Usage("local/bge-m3", 1_000_000, 0).cost_usd == 0


def test_total_budget(monkeypatch):
    monkeypatch.setattr(settings, "ai_budget_usd", 0.05)
    pay()
    pay()
    assert refused() == "budget_reached"  # 0.04 is spent, and a third call could cost 0.02
    assert spend.spent() == pytest.approx(0.04)


def test_daily_limits_for_everyone_and_for_one_user(monkeypatch, ledger):
    yesterday = {"at": int(time.time()) - 86400, "user": "a", "cost_usd": 50}
    ledger.write_text(json.dumps(yesterday) + "\n")
    monkeypatch.setattr(settings, "daily_cost_per_user_usd", 0.03)
    pay()
    assert refused() == "daily_limit"
    spend.current_user.set("b")
    pay()  # another user can still ask
    spend.current_user.set("c")
    monkeypatch.setattr(settings, "daily_cost_limit_usd", 0.05)
    assert refused() == "daily_limit"  # but not when everyone together is at the limit
    with pytest.raises(AppError):
        monkeypatch.setattr(settings, "daily_cost_limit_usd", 0.04)
        spend.check_daily("c")


async def test_many_calls_at_once_cannot_pass_the_budget(monkeypatch):
    monkeypatch.setattr(settings, "ai_budget_usd", 0.05)

    async def one():
        with paid_call("claude-sonnet-5-6", 5000, 1000) as call:
            await asyncio.sleep(0.01)
            call.usage = Usage("claude-sonnet-5-6", 5000, 1000)
    results = await asyncio.gather(*(one() for _ in range(20)), return_exceptions=True)
    assert results.count(None) == 2 and spend.spent() == pytest.approx(0.04)
    assert not spend._reserved


async def test_a_stopped_call_still_counts_its_input():
    async def one():
        with paid_call("claude-sonnet-5-6", 5000, 1000):
            await asyncio.sleep(10)
    task = asyncio.create_task(one())
    await asyncio.sleep(0)
    task.cancel()
    await asyncio.wait([task])
    assert spend.spent() == pytest.approx(0.01) and not spend._reserved


def test_a_failed_call_costs_nothing():
    with pytest.raises(ValueError), paid_call("claude-sonnet-5-6", 5000, 1000):
        raise ValueError
    assert spend.spent() == 0 and not spend._reserved
