"""Guards the money. Every OpenAI call first reserves the most it can cost, and pays back the rest afterwards.

The sums are in the Firestore collection "spending", which the app can neither read nor write. If the function
dies in the middle of a call, the reserved amount stays counted. So the real cost is never higher than the sums.
"""

import logging
import random
import time
from datetime import UTC, datetime

from firebase_admin import firestore

from problem import Problem

TOTAL_USD = 8.0  # for all time. After a recharge, write the new sum of all credit into the field "credit" (a number)
# of the record spending/everyone in the Firebase console. It counts instead of this number.
DAY_USD = 3.0  # everyone together
USER_DAY_USD = 1.0
QUESTIONS_PER_HOUR = 20  # for each user
CALLS_PER_HOUR = 120  # for each user, with titles and status. A question of the app needs three or four
FREE_PER_DAY = 15  # for each user. All users share the 50 free questions a day of OpenRouter

# US dollars per million tokens (input, output). Checked 30 December 2026.
PRICES = {"gpt-6.1-terra": (1.00, 5.00), "gpt-6-luna": (0.10, 0.50)}
SEARCH_USD = 0.01  # one internet search. The text it finds is billed as input tokens


def cost(model: str, tokens_in: int, tokens_out: int, searches: int = 0) -> float:
    price_in, price_out = PRICES[model]
    return (tokens_in * price_in + tokens_out * price_out) / 1_000_000 + searches * SEARCH_USD


def _refs(uid: str):
    everyone = firestore.client().collection("spending").document("everyone")
    return everyone, everyone.collection("users").document(uid)


def _credit(everyone: dict) -> float:
    credit = everyone.get("credit")
    return credit if isinstance(credit, int | float) else TOTAL_USD


def _read(ref, transaction=None) -> dict:
    """Sums of an older day do not count any more."""
    data = ref.get(transaction=transaction).to_dict() or {}
    if data.get("day") != datetime.now(UTC).strftime("%Y-%m-%d"):
        data["today"] = 0.0
    return data


def _check_money(everyone: dict, user: dict, usd: float) -> None:
    if everyone.get("total", 0) + usd > _credit(everyone):
        raise Problem(503, "budget_reached", "The spending limit for OpenAI is reached. Use a free model.")
    if everyone.get("today", 0) + usd > DAY_USD or user.get("today", 0) + usd > USER_DAY_USD:
        raise Problem(429, "daily_limit",
                      "The daily limit for the paid model is reached. Try again tomorrow, or use a free model.")


@firestore.transactional
def _add(transaction, uid: str, usd: float, question: bool, check: bool) -> None:
    now = datetime.now(UTC)
    day, hour = now.strftime("%Y-%m-%d"), now.strftime("%Y-%m-%d %H")
    everyone_ref, user_ref = _refs(uid)
    everyone, user = _read(everyone_ref, transaction), _read(user_ref, transaction)
    asked = user.get("asked", 0) if user.get("hour") == hour else 0
    if check and usd:  # the free model has only the limits below
        _check_money(everyone, user, usd)
    if check:
        if question and asked >= QUESTIONS_PER_HOUR:
            raise Problem(429, "hourly_limit",
                          f"You reached the limit of {QUESTIONS_PER_HOUR} questions in an hour. "
                          "Try again later, or use the AI on your phone.")
    free = user.get("free", 0) if user.get("day") == day else 0
    if check and question and not usd:
        if free >= FREE_PER_DAY:
            raise Problem(429, "free_daily_limit", f"You reached the limit of {FREE_PER_DAY} free online questions "
                          "for today. Use the AI on your phone, or try again tomorrow.")
        free += 1
    # Money back from a call that began before midnight must not make today's sum negative.
    transaction.set(everyone_ref, {"day": day, "today": max(0.0, everyone.get("today", 0) + usd),
                                   "total": max(0.0, everyone.get("total", 0) + usd)}, merge=True)
    transaction.set(user_ref, {"day": day, "today": max(0.0, user.get("today", 0) + usd),
                               "hour": hour, "asked": asked + question, "free": free}, merge=True)


@firestore.transactional
def _count(transaction, ref) -> None:
    hour = datetime.now(UTC).strftime("%Y-%m-%d %H")
    user = ref.get(transaction=transaction).to_dict() or {}
    calls = user.get("calls", 0) if user.get("callsHour") == hour else 0
    if calls >= CALLS_PER_HOUR:
        raise Problem(429, "hourly_limit", "Too many requests in an hour. Try again later, or use the AI on your phone.")
    transaction.set(ref, {"callsHour": hour, "calls": calls + 1}, merge=True)


def count(uid: str) -> None:
    """Every call, also one that costs no money."""
    _count(firestore.client().transaction(), _refs(uid)[1])


def forget(uid: str) -> None:
    _refs(uid)[1].delete()


def left(uid: str) -> tuple[float, float]:
    """In all, and for this user today."""
    everyone, user = (_read(ref) for ref in _refs(uid))
    return (_credit(everyone) - everyone.get("total", 0),
            min(DAY_USD - everyone.get("today", 0), USER_DAY_USD - user.get("today", 0)))


def reserve(uid: str, usd: float, question: bool = False) -> None:
    _add(firestore.client().transaction(), uid, usd, question, True)


def settle(uid: str, reserved: float, real: float) -> None:
    for attempt in range(4):
        try:
            return _add(firestore.client().transaction(), uid, real - reserved, False, False)
        except ValueError:  # many calls at once change the same record, and nothing was saved
            problem = "busy"
            time.sleep(random.uniform(0.05, 0.2) * attempt)
        except Exception as e:  # it may be saved. A second try could give the money back twice
            problem = type(e).__name__
            break
    # The answer is fine, and the higher reserved amount stays counted.
    logging.error("costs not settled: %s", problem)
