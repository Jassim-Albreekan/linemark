import asyncio
import uuid

import firebase_admin
import httpx
import pytest
from conftest import token
from firebase_admin import auth
from google.auth.credentials import AnonymousCredentials

from app import chatstore, db
from app.config import settings
from app.generation import runs
from app.main import app

SENTENCE = "This handbook sentence is long enough to be streamed to the phone word by word."


@pytest.fixture
async def user(user):
    """A user with one document, so that questions reach the AI."""
    await user.add_document("handbook.txt", SENTENCE)
    return user


def text_of(ev):
    return "".join(d["text"] for name, d in ev if name == "token")


async def until(check, seconds=10):
    for _ in range(int(seconds / 0.02)):
        if result := await check():
            return result
        await asyncio.sleep(0.02)
    raise AssertionError("timed out")


async def finished(user, chat_id):
    """Waits until the run has ended, including the title, which comes after the 'done' event."""
    async def check():
        return runs.get(user.uid, chat_id) is None
    await until(check)


@pytest.mark.parametrize("headers, status, code", [
    ({}, 401, "missing_token"),
    ({"Authorization": "Basic abc"}, 401, "missing_token"),
    ({"Authorization": "Bearer nonsense"}, 401, "invalid_token"),
    ({"Authorization": f"Bearer {token('u', aud='other-project')}"}, 401, "invalid_token"),
    ({"Authorization": f"Bearer {token('u', verified=False)}"}, 403, "email_not_verified"),
])
async def test_bad_tokens(headers, status, code):
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as c:
        for method, path in [("POST", "/v1/chats/12345678/messages"), ("DELETE", "/v1/chats/12345678"),
                             ("POST", "/v1/chats/12345678/stop")]:
            r = await c.request(method, path, headers=headers)
            assert (r.status_code, r.json()["error"]["code"]) == (status, code)


async def test_expired_token(user, monkeypatch):
    # The emulator does not check the expiry time, so raise what the real check raises.
    def expired(*_, **__):
        raise auth.ExpiredIdTokenError("expired", None)
    monkeypatch.setattr(auth, "verify_id_token", expired)
    r = await user.delete("/v1/chats/12345678")
    assert (r.status_code, r.json()["error"]["code"]) == (401, "invalid_token")


def test_production_mode_rejects_unsigned_tokens(monkeypatch):
    monkeypatch.delenv("FIREBASE_AUTH_EMULATOR_HOST")

    class NoCredential(firebase_admin.credentials.Base):
        def get_credential(self):
            return AnonymousCredentials()
    real = firebase_admin.initialize_app(NoCredential(), {"projectId": "demo-test"}, name="production-check")
    with pytest.raises(auth.InvalidIdTokenError):
        auth.verify_id_token(token("attacker"), app=real)


async def test_health(user):
    assert (await user.get("/health")).json() == {"status": "ok", "database": "ok"}


async def test_answer_is_streamed_and_saved(user):
    chat = await user.new_chat()
    r, ev = await user.ask(chat, "How are you today my friend?", "message-0001")
    assert r.headers["content-type"].startswith("text/event-stream")
    assert ev[0] == ("meta", {"messageId": "message-0001_a"})
    assert ev[-1] == ("done", {"status": "complete"})
    assert len([e for e in ev if e[0] == "token"]) > 1
    question, answer = await user.messages(chat)
    assert (question["message"], question["isSentByMe"]) == ("How are you today my friend?", True)
    assert (answer["message"], answer["isSentByMe"], answer["status"]) == (text_of(ev), False, "complete")
    await finished(user, chat)
    saved = await chatstore.get_chat(user.uid, chat)
    assert (saved["chatTitle"], saved["titleSource"]) == ("How are you today my friend", "auto")
    log = await db.pool().fetchrow("SELECT * FROM query_logs WHERE chat_id = $1", chat)
    assert log["total_ms"] is not None and log["message_id"] == "message-0001_a"


async def test_title_keeps_user_choice_and_falls_back(user, fresh_llm):
    mine = await user.new_chat(chatTitle="My title", titleSource="user")
    await user.ask(mine, "Hello there")
    await finished(user, mine)
    assert (await chatstore.get_chat(user.uid, mine))["chatTitle"] == "My title"

    fresh_llm.fail_complete = True
    chat = await user.new_chat()
    question = "كم عدد أيام الإجازة السنوية للموظف الجديد في السنة الأولى من العمل؟"
    await user.ask(chat, question)
    await finished(user, chat)
    assert (await chatstore.get_chat(user.uid, chat))["chatTitle"] == question[:40].strip()


async def test_history_belongs_to_one_chat(user, fresh_llm):
    a, b = await user.new_chat(), await user.new_chat()
    await user.ask(a, "first in A")
    await user.ask(b, "first in B")
    await finished(user, a)
    fresh_llm.calls.clear()
    await user.ask(a, "second in A")
    history = next(c for c in fresh_llm.calls if "history" in c)["history"]
    assert [m["role"] for m in history] == ["user", "assistant"]
    assert history[0]["content"] == "first in A"


async def test_other_users_chat_is_not_found(user, other):
    chat = await user.new_chat()
    r, _ = await other.ask(chat, "let me in")
    assert (r.status_code, r.json()["error"]["code"]) == (404, "chat_not_found")
    await user.ask(chat, "mine")
    assert (await other.delete(f"/v1/chats/{chat}")).status_code == 204  # only touches the caller's own path
    assert len(await user.messages(chat)) == 2


@pytest.mark.parametrize("body", [
    {"text": "", "clientMessageId": "12345678"}, {"text": "   ", "clientMessageId": "12345678"},
    {"text": "x" * 2001, "clientMessageId": "12345678"}, {"text": "hi", "clientMessageId": "a/b/c/d/e"},
    {"text": "hi"}, {},
])
async def test_invalid_questions(user, body):
    r = await user.post(f"/v1/chats/{await user.new_chat()}/messages", json=body)
    assert (r.status_code, r.json()["error"]["code"]) == (400, "invalid_request")


async def test_provider_failure_then_retry(user, fresh_llm):
    chat = await user.new_chat()
    fresh_llm.fail_after = 2
    _, ev = await user.ask(chat, "one two three four", "message-0002")
    assert ev[-1][0] == "error" and ev[-1][1]["code"] == "ai_unavailable"
    answer = (await user.messages(chat))[-1]
    assert (answer["status"], answer["errorCode"]) == ("error", "ai_unavailable")
    fresh_llm.fail_after = None
    _, ev = await user.ask(chat, "one two three four", "message-0002")
    assert ev[-1] == ("done", {"status": "complete"})
    messages = await user.messages(chat)
    assert [m["status"] for m in messages] == ["complete", "complete"]  # replaced, not duplicated


async def test_retry_of_a_finished_question_replays_it(user, fresh_llm):
    chat = await user.new_chat()
    _, first = await user.ask(chat, "same question", "message-0003")
    await finished(user, chat)
    fresh_llm.calls.clear()
    _, again = await user.ask(chat, "same question", "message-0003")
    assert text_of(first) == text_of(again) and not fresh_llm.calls
    assert len(await user.messages(chat)) == 2


async def test_message_id_cannot_be_reused_for_another_question(user):
    chat = await user.new_chat()
    await user.ask(chat, "first question", "message-0009")
    await finished(user, chat)
    r, _ = await user.ask(chat, "another question", "message-0009")
    assert (r.status_code, r.json()["error"]["code"]) == (409, "message_id_reused")


async def test_answer_survives_a_lost_connection_and_can_be_joined(user, fresh_llm):
    chat = await user.new_chat()
    fresh_llm.delay = 0.05
    phone = asyncio.create_task(user.ask(chat, "a b c d e f g h", "message-0004"))

    async def running():
        return runs.get(user.uid, chat)
    await until(running)
    phone.cancel()  # the phone goes offline
    r, _ = await user.ask(chat, "something else")
    assert r.json()["error"]["code"] == "answer_in_progress"
    _, ev = await user.ask(chat, "a b c d e f g h", "message-0004")
    assert text_of(ev) == f"{SENTENCE} [1]"
    assert len([c for c in fresh_llm.calls if "sources" in c]) == 1
    assert (await user.messages(chat))[-1]["status"] == "complete"


async def test_stop_keeps_the_text_so_far(user, fresh_llm):
    chat = await user.new_chat()
    fresh_llm.delay = 0.1
    phone = asyncio.create_task(user.ask(chat, "a b c d e f g h i j k l"))

    async def some_text():
        run = runs.get(user.uid, chat)
        return run and any(n == "token" for n, _ in run._events)
    await until(some_text)
    assert (await user.post(f"/v1/chats/{chat}/stop")).status_code == 204
    _, ev = await phone
    assert ev[-1] == ("done", {"status": "stopped"})
    answer = (await user.messages(chat))[-1]
    assert answer["status"] == "stopped" and answer["message"] == text_of(ev)
    assert (await user.post(f"/v1/chats/{chat}/stop")).status_code == 204  # nothing to stop is fine


async def test_a_double_tap_on_stop_still_saves_the_text(user, fresh_llm):
    chat = await user.new_chat()
    fresh_llm.delay = 0.1
    phone = asyncio.create_task(user.ask(chat, "a b c d e f g h i j k l"))

    async def some_text():
        run = runs.get(user.uid, chat)
        return run and any(n == "token" for n, _ in run._events)
    await until(some_text)
    await asyncio.gather(*(user.post(f"/v1/chats/{chat}/stop") for _ in range(4)))
    _, ev = await phone
    assert ev[-1] == ("done", {"status": "stopped"})
    assert (await user.messages(chat))[-1]["message"] == text_of(ev)


async def test_stop_before_the_answer_starts(user, monkeypatch):
    chat = await user.new_chat()
    waiting, go = asyncio.Event(), asyncio.Event()
    get_chat = chatstore.get_chat

    async def slow(*args):
        waiting.set()
        await go.wait()
        return await get_chat(*args)
    monkeypatch.setattr(chatstore, "get_chat", slow)
    phone = asyncio.create_task(user.ask(chat, "hello there"))
    await waiting.wait()
    assert (await user.post(f"/v1/chats/{chat}/stop")).status_code == 204
    go.set()
    r, _ = await phone
    assert r.json()["error"]["code"] == "stopped" and await user.messages(chat) == []
    r, _ = await user.ask(chat, "hello again")  # the stop does not touch the next question
    assert r.status_code == 200


async def test_a_run_that_is_cancelled_at_once_does_not_block_the_chat():
    async def work(run):
        raise AssertionError("never starts")
    run = runs.start("someone", "chat", "m", work)
    await runs.cancel("someone", "chat", stop=False)
    assert runs.get("someone", "chat") is None
    assert [e async for e in run.events()] == []


async def test_failed_delete_can_be_tried_again(user, monkeypatch):
    chat = await user.new_chat()
    await user.ask(chat, "question")
    await finished(user, chat)

    async def broken(*_):
        raise TimeoutError
    with monkeypatch.context() as m:
        m.setattr(type(chatstore.client()), "recursive_delete", broken)
        assert (await user.delete(f"/v1/chats/{chat}")).status_code >= 500
    assert (await chatstore.chat_ref(user.uid, chat).get()).exists
    assert (await user.delete(f"/v1/chats/{chat}")).status_code == 204
    assert await user.messages(chat) == []


async def test_delete_removes_messages_and_logs(user):
    chat = await user.new_chat()
    for i in range(3):
        await user.ask(chat, f"question {i}")
        await finished(user, chat)
    assert len(await user.messages(chat)) == 6
    assert (await user.delete(f"/v1/chats/{chat}")).status_code == 204
    assert await user.messages(chat) == []
    assert not (await chatstore.chat_ref(user.uid, chat).get()).exists
    assert await db.pool().fetchval("SELECT count(*) FROM query_logs WHERE chat_id = $1", chat) == 0
    assert (await user.delete(f"/v1/chats/{chat}")).status_code == 204  # deleting twice is fine


async def test_delete_during_an_answer_leaves_nothing(user, fresh_llm):
    chat = await user.new_chat()
    fresh_llm.delay = 0.1
    phone = asyncio.create_task(user.ask(chat, "a b c d e f g h i j k l"))

    async def some_text():
        run = runs.get(user.uid, chat)
        return run and any(n == "token" for n, _ in run._events)
    await until(some_text)
    assert (await user.delete(f"/v1/chats/{chat}")).status_code == 204
    await phone
    await asyncio.sleep(0.3)
    assert await user.messages(chat) == []
    assert not (await chatstore.chat_ref(user.uid, chat).get()).exists


async def test_late_save_after_delete_is_refused(user):
    """The same trap, as if another server had deleted the chat."""
    chat = await user.new_chat()
    await chatstore.delete_chat(user.uid, chat)
    message = {"messageId": "late", "message": "x", "isSentByMe": False, "status": "complete"}
    assert await chatstore.save_message(user.uid, chat, message) is False
    assert await user.messages(chat) == []


async def test_hourly_limit_holds_for_parallel_questions(user, monkeypatch):
    monkeypatch.setattr(settings, "questions_per_hour", 3)
    chats = [await user.new_chat() for _ in range(6)]
    results = await asyncio.gather(*(user.ask(c, "hi there") for c in chats))
    assert sorted(r.status_code for r, _ in results) == [200] * 3 + [429] * 3
    for c in chats:
        await finished(user, c)
        await user.delete(f"/v1/chats/{c}")
    r, _ = await user.ask(await user.new_chat(), "again")
    assert r.json()["error"]["code"] == "hourly_limit"  # deleting chats does not reset the limit


async def test_daily_cost_limit(user, monkeypatch):
    monkeypatch.setattr(settings, "daily_cost_limit_usd", 0.0)
    r, _ = await user.ask(await user.new_chat(), "hi there", model="paid")
    assert (r.status_code, r.json()["error"]["code"]) == (429, "daily_limit")


async def test_database_down(user, monkeypatch):
    class Down:
        def acquire(self):
            raise ConnectionRefusedError

        async def fetchval(self, *_):
            raise ConnectionRefusedError
    chat = await user.new_chat()
    monkeypatch.setattr(db, "_pool", Down())
    r, _ = await user.ask(chat, "hi there")
    assert (r.status_code, r.json()["error"]["code"]) == (503, "database_unavailable")
    assert (await user.get("/health")).status_code == 503


async def test_unexpected_errors_hide_details(user, monkeypatch):
    async def boom(*_):
        raise RuntimeError("secret detail")
    monkeypatch.setattr(chatstore, "get_chat", boom)
    r, _ = await user.ask(str(uuid.uuid4()), "hi there")
    assert r.status_code == 500 and "secret" not in r.text
