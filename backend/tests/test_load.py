"""20 questions at the same time, from different users and chats. Nothing may get mixed up or lost."""

import asyncio
import uuid

from conftest import Client
from test_answers import citations
from test_chats import finished, text_of

from app import db


async def test_twenty_questions_at_once(fresh_llm):
    fresh_llm.delay = 0.02
    users = [Client(f"load-{i}-{uuid.uuid4().hex[:6]}") for i in range(5)]
    try:
        await asyncio.gather(*(u.add_document(f"file-{i}.txt", "\n\n".join(
            f"Topic{n} belongs to user{i} and has the secret word user{i}topic{n}." for n in range(4)))
            for i, u in enumerate(users)))
        jobs = [(i, u, n, await u.new_chat()) for i, u in enumerate(users) for n in range(4)]
        results = await asyncio.gather(*(u.ask(chat, f"What belongs to Topic{n}?") for _, u, n, chat in jobs))
        for (i, u, n, chat), (r, ev) in zip(jobs, results, strict=True):
            assert r.status_code == 200 and ev[-1] == ("done", {"status": "complete"})
            assert f"user{i}topic{n}." in text_of(ev)
            assert {c["documentName"] for c in citations(ev)} == {f"file-{i}.txt"}
            question, answer = await u.messages(chat)
            assert question["message"] == f"What belongs to Topic{n}?" and answer["message"] == text_of(ev)
            await finished(u, chat)
        logs = await db.pool().fetchval("SELECT count(*) FROM query_logs WHERE user_id LIKE 'load-%'")
        assert logs == 20
    finally:
        for u in users:
            await u.aclose()
