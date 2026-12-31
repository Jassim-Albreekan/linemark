"""The choice between the free and the paid model. OpenAI itself is replaced by recorded-looking replies."""

import asyncio
import json
import time
import uuid

import httpx
import openai
import pytest

from app import db
from app.config import settings
from app.errors import AppError
from app.ingestion import vectors
from app.providers import embeddings, models, spend
from app.providers.embeddings import OpenAIEmbedder, get_embedder
from app.providers.llm import Cite, OpenAILLM, Source, Text, WebCite, get_llm
from app.providers.spend import Usage


@pytest.fixture(autouse=True)
def money(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, "ai_ledger_path", tmp_path / "ledger.jsonl")
    get_llm("paid").calls.clear()
    get_llm("paid").delay = 0.0


async def stored(document_id: str) -> dict[str, int]:
    rows = await db.pool().fetch(
        "SELECT v.model, count(*) FROM chunk_vectors v JOIN chunks c ON c.id = v.chunk_id"
        " WHERE c.document_id = $1 GROUP BY 1", uuid.UUID(document_id))
    return {r["model"]: r["count"] for r in rows}


# ---------- what the user sees and picks ----------

async def test_list_says_what_is_free(user, monkeypatch):
    body = (await user.get("/v1/models")).json()
    assert [(m["id"], m["free"], m["available"]) for m in body["items"]] == [("free", True, True), ("paid", False, True)]
    assert body["default"] == "free" and "OpenAI" in body["items"][1]["note"]
    monkeypatch.setattr(settings, "paid_llm", "openai")
    body = (await user.get("/v1/models")).json()
    assert not body["items"][1]["available"]  # no key
    assert "internet" in body["items"][1]["note"] and "internet" not in body["items"][0]["note"]
    monkeypatch.setattr(settings, "paid_web_search", False)
    assert "internet" not in (await user.get("/v1/models")).json()["items"][1]["note"]
    assert (await user.get("/v1/models", headers={"Authorization": ""})).status_code == 401


async def test_paid_does_both_jobs_and_only_when_chosen(user, fresh_llm):
    document = await user.add_document("a.txt", "The forklift lifts 2,500 kg.")
    chat = await user.new_chat()
    await user.ask(chat, "What does the forklift lift?")
    assert list(await stored(document)) == ["local/fake"]  # the text was not given to the paid model
    assert fresh_llm.calls and not get_llm("paid").calls
    fresh_llm.calls.clear()

    _, ev = await user.ask(await user.new_chat(), "What does the forklift lift?", model="paid")
    assert dict(ev)["citations"]["items"][0]["quote"] == "The forklift lifts 2,500 kg."
    assert await stored(document) == {"local/fake": 1, "local/fake-paid": 1}
    assert get_llm("paid").calls and not fresh_llm.calls
    used = {r["model"] for r in await db.pool().fetch("SELECT model FROM query_logs WHERE user_id = $1", user.uid)}
    assert used == {"local/fake", "local/fake-paid"}


async def test_title_and_follow_up_use_the_chosen_model(user, fresh_llm):
    await user.add_document("a.txt", "The forklift lifts 2,500 kg.")
    chat = await user.new_chat()
    for question in ("What does the forklift lift?", "And how much is that?"):
        while (await user.ask(chat, question, model="paid"))[0].status_code == 409:
            await asyncio.sleep(0.02)
    assert not fresh_llm.calls
    assert [c for c in get_llm("paid").calls if "prompt" in c]


async def test_paid_without_a_key_is_refused_and_not_counted(user, monkeypatch):
    monkeypatch.setattr(settings, "paid_llm", "openai")
    chat = await user.new_chat()
    r, _ = await user.ask(chat, "hello there", model="paid")
    assert (r.status_code, r.json()["error"]["code"]) == (503, "ai_not_configured")
    assert not await db.pool().fetchval("SELECT count(*) FROM ai_usage WHERE user_id = $1", user.uid)
    assert (await user.ask(chat, "hello there", model="something"))[0].status_code == 400


async def test_free_model_still_works_after_the_daily_limit(user, monkeypatch):
    monkeypatch.setattr(settings, "daily_cost_limit_usd", 0)
    r, _ = await user.ask(await user.new_chat(), "hello", model="paid")
    assert r.json()["error"]["code"] == "daily_limit" and "free model" in r.json()["error"]["message"]
    r, ev = await user.ask(await user.new_chat(), "hello", model="free")
    assert ev[-1] == ("done", {"status": "complete"})


async def test_a_server_without_local_models_offers_only_paid(monkeypatch):
    monkeypatch.setattr(settings, "free_llm", "")
    assert models.default() == models.choose(None) == "paid"
    with pytest.raises(AppError):
        models.choose("free")


async def test_questions_at_once_pay_only_once_for_a_document(user, monkeypatch):
    document = await user.add_document("a.txt", "One. Two. Three.")
    embedder, texts = get_embedder("paid"), []
    embed = embedder.embed

    async def counted(batch):
        texts.extend(batch)
        await asyncio.sleep(0.05)
        return await embed(batch)
    monkeypatch.setattr(embedder, "embed", counted)
    await asyncio.gather(*(vectors.fill(user.uid, None, embedder) for _ in range(5)))
    assert len(texts) == 1 and (await stored(document))["local/fake-paid"] == 1


async def test_other_users_and_unchosen_documents_are_not_sent(user, other):
    mine, second = await user.add_document("a.txt", "Mine."), await user.add_document("b.txt", "Second.")
    theirs = await other.add_document("a.txt", "Theirs.")
    await vectors.fill(user.uid, [uuid.UUID(mine), uuid.UUID(theirs)], get_embedder("paid"))
    assert "local/fake-paid" in await stored(mine)
    assert "local/fake-paid" not in await stored(second) and "local/fake-paid" not in await stored(theirs)


# ---------- the real OpenAI client, against replies in the format of OpenAI's documentation ----------

def client(respond) -> openai.AsyncOpenAI:
    return openai.AsyncOpenAI(api_key="test", max_retries=0,
                              http_client=httpx.AsyncClient(transport=httpx.MockTransport(respond)))


def sse(*texts, finish="stop", usage=True) -> str:
    def part(**more):
        return {"id": "c", "object": "chat.completion.chunk", "created": 1, "model": "m", "choices": [], **more}
    parts = [part(choices=[{"index": 0, "delta": {"content": t}, "finish_reason": None}]) for t in texts]
    parts.append(part(choices=[{"index": 0, "delta": {}, "finish_reason": finish}]))
    if usage:
        parts.append(part(usage={"prompt_tokens": 900, "completion_tokens": 40, "total_tokens": 940}))
    return "".join(f"data: {json.dumps(p)}\n\n" for p in parts) + "data: [DONE]\n\n"


@pytest.fixture
def paid(monkeypatch):
    monkeypatch.setattr(settings, "openai_api_key", "test")
    monkeypatch.setattr(settings, "paid_web_search", False)

    def make(respond):
        llm = OpenAILLM()
        llm.client = client(respond)
        return llm
    return make


def stream(text):
    return httpx.Response(200, headers={"content-type": "text/event-stream"}, text=text)


async def test_openai_answer_with_citations_and_cost(paid):
    sent = []

    def respond(request):
        sent.append(json.loads(request.content))
        return stream(sse("21 days", " [", "2]. Ask", " HR."))
    llm = paid(respond)
    got = [e async for e in llm.stream_answer("rules", [], "How long?", [Source("A", ["A1", "A2"])])]
    assert "".join(e.text for e in got if isinstance(e, Text)) == "21 days. Ask HR."
    assert Cite(0, 1, 2) in got and got[-1] == Usage("gpt-6.1-terra", 900, 40)
    assert spend.spent() == pytest.approx(900 / 1e6 * 1 + 40 / 1e6 * 5) and not spend._reserved
    assert sent[0]["model"] == "gpt-6.1-terra" and sent[0]["store"] is False
    assert "max_tokens" not in sent[0] and "temperature" not in sent[0]  # not accepted by these models
    await llm.complete("rules", "title please")
    assert sent[1]["model"] == "gpt-6-luna"


async def test_openai_stopped_answer_is_still_counted(paid):
    llm = paid(lambda _: stream(sse("One", " two", " three")))
    events = llm.stream_answer("rules", [], "Hi", [])
    await anext(events)
    await events.aclose()
    for _ in range(5):
        await asyncio.sleep(0)  # the inner stream closes in the next steps
    assert spend.spent() > 0 and not spend._reserved


@pytest.mark.parametrize(("status", "code", "expected"), [
    (401, "invalid_api_key", "ai_not_configured"), (429, "rate_limit_exceeded", "ai_busy"),
    (429, "insufficient_quota", "ai_no_credit"), (429, "credit_balance_exhausted", "ai_no_credit"),
    (429, "project_spend_limit_exceeded", "ai_no_credit"), (429, None, "ai_busy"), (500, None, "ai_unavailable")])
async def test_openai_errors(paid, status, code, expected):
    def respond(_):
        return httpx.Response(status, json={"error": {"message": "secret detail", "code": code, "type": "x"}})
    with pytest.raises(AppError) as e:
        await paid(respond).complete("rules", "x")
    assert e.value.code == expected and "secret" not in e.value.message
    embedder = OpenAIEmbedder()
    embedder.client = client(respond)
    with pytest.raises(AppError) as e:
        await embedder.embed(["x"])
    assert e.value.code == expected and spend.spent() == 0


@pytest.mark.parametrize(("finish", "expected"), [("length", "answer_too_long"), ("content_filter", "ai_refused")])
async def test_openai_unfinished_answers_are_errors(paid, finish, expected):
    with pytest.raises(AppError) as e:
        [_ async for _ in paid(lambda _: stream(sse("Half", finish=finish))).stream_answer("r", [], "Hi", [])]
    assert e.value.code == expected and spend.spent() > 0


async def test_openai_vectors_keep_their_order(paid):
    def respond(request):
        body = json.loads(request.content)
        assert (body["model"], body["dimensions"]) == ("text-embedding-3-large", embeddings.DIMENSIONS)
        data = [{"object": "embedding", "index": i, "embedding": [float(len(t))]} for i, t in enumerate(body["input"])]
        return httpx.Response(200, json={"object": "list", "model": "m", "data": data[::-1],
                                         "usage": {"prompt_tokens": 7, "total_tokens": 7}})
    embedder = OpenAIEmbedder()
    embedder.client = client(respond)
    got, used = await embedder.embed(["a", "bb", "ccc"])
    assert got == [[1.0], [2.0], [3.0]] and used.input_tokens == 7


# ---------- the internet: OpenAI's Responses API with the web_search tool ----------

PAGE = "https://example.com/a_(b)?x=1&utm_source=openai"
SEARCH = {"type": "web_search_call", "id": "ws", "status": "completed", "action": {"type": "search", "queries": ["q"]}}


def web_reply(*texts, end="completed", searches=1, annotations=(), **response) -> str:
    """A stream in the format of OpenAI's documentation."""
    events = [{"type": "response.output_item.added", "output_index": 0, "item": SEARCH}] * searches
    events += [{"type": "response.output_text.delta", "item_id": "m", "output_index": 1, "content_index": 0,
                "delta": t, "logprobs": []} for t in texts]
    events += [{"type": "response.output_text.annotation.added", "item_id": "m", "output_index": 1,
                "content_index": 0, "annotation_index": i,
                "annotation": {"type": "url_citation", "start_index": 0, "end_index": 1, "url": u, "title": t}}
               for i, (u, t) in enumerate(annotations)]
    if end:
        events.append({"type": f"response.{end}", "response": {
            "id": "r", "object": "response", "created_at": 1, "model": "m", "output": [], "status": end,
            "usage": {"input_tokens": 9000, "output_tokens": 50, "total_tokens": 9050}, **response}})
    return "".join(f"event: {e['type']}\ndata: {json.dumps({'sequence_number': n, **e})}\n\n"
                   for n, e in enumerate(events))


@pytest.fixture
def web(paid, monkeypatch):
    monkeypatch.setattr(settings, "paid_web_search", True)
    return paid


async def told(llm, sources=()) -> tuple[str, list]:
    events = [e async for e in llm.stream_answer("rules", [], "What is new?", list(sources))]
    return "".join(e.text for e in events if isinstance(e, Text)), [e for e in events if not isinstance(e, Text)]


async def test_web_answer_has_links_and_costs(web):
    sent = []

    def respond(request):
        sent.append((request.url.path, json.loads(request.content)))
        return stream(web_reply("Rates fell. ", f"([example.com]({PAGE}))", " More soon.",
                                annotations=[(PAGE, "Rates today")]))
    llm = web(respond)
    text, rest = await told(llm)
    assert llm.web and text == "Rates fell. More soon."
    assert rest == [WebCite(PAGE, "example.com", True), WebCite(PAGE, "Rates today", False),
                    Usage("gpt-6.1-terra", 9000, 50, 1)]
    path, body = sent[0]
    assert path == "/v1/responses" and body["model"] == "gpt-6.1-terra" and body["store"] is False
    assert body["tools"] == [{"type": "web_search", "search_context_size": "low"}] and body["max_tool_calls"] == 3
    assert body["reasoning"] == {"effort": "none"} and body["max_output_tokens"] == 2000
    assert body["instructions"].startswith("rules") and body["input"][-1]["role"] == "user"
    assert spend.spent() == pytest.approx(9000 / 1e6 * 1 + 50 / 1e6 * 5 + 0.01) and not spend._reserved


@pytest.mark.parametrize(("answer", "text", "cites"), [
    (f"One ([a.com]({PAGE})). Two", "One. Two", [WebCite(PAGE, "a.com", True)]),
    (f"One [a]({PAGE}) and (really) [so]", "One and (really) [so]", [WebCite(PAGE, "a", True)]),
    ("One ([a](https://a.com/), [b](https://b.com/x)) two", "One two",
     [WebCite("https://a.com/", "a", True), WebCite("https://b.com/x", "b", True)]),
    (f"Doc [2]. Web ([a]({PAGE}))", "Doc. Web", [Cite(0, 1, 2), WebCite(PAGE, "a", True)]),
    (f'One ([a]({PAGE} "Rates (new) today")). Two', "One. Two", [WebCite(PAGE, "a", True)]),
    (f'واحد [أ]({PAGE} "أسعار اليوم") اثنان', "واحد اثنان", [WebCite(PAGE, "أ", True)]),
])
async def test_web_links_cut_anywhere(web, answer, text, cites):
    for pieces in ([answer], list(answer), [answer[i:i + 7] for i in range(0, len(answer), 7)]):
        got, rest = await told(web(lambda _, p=pieces: stream(web_reply(*p))), [Source("A", ["A1", "A2"])])
        assert (got, rest[:-1]) == (text, cites)


@pytest.mark.parametrize(("end", "response", "expected"), [
    ("incomplete", {"incomplete_details": {"reason": "max_output_tokens"}}, "answer_too_long"),
    ("incomplete", {"incomplete_details": {"reason": "content_filter"}}, "ai_refused"),
    ("failed", {"error": {"code": "server_error", "message": "secret detail"}}, "ai_unavailable"),
    (None, {}, "ai_unavailable"),  # the connection ended without a last event
])
async def test_web_answer_errors(web, end, response, expected):
    with pytest.raises(AppError) as e:
        await told(web(lambda _: stream(web_reply("Half", end=end, **response))))
    assert e.value.code == expected and "secret" not in e.value.message
    assert spend.spent() >= 0.01 and not spend._reserved  # the search was made, so it counts


async def test_stopped_web_answer_counts_the_search(web):
    events = web(lambda _: stream(web_reply("One", " two", " three", searches=2))).stream_answer("r", [], "Hi", [])
    await anext(events)
    await events.aclose()
    for _ in range(5):
        await asyncio.sleep(0)
    assert spend.spent() >= 0.02 and not spend._reserved


def test_many_links_do_not_block_the_server():
    """The patterns run in the one server process, so a slow one would stop every user."""
    for between in (" ", "\n\n", " , "):
        for end in (") done", " done", ""):
            text = "(" + between.join(["[a](https://a.co)"] * 60) + end
            started = time.perf_counter()
            OpenAILLM._maybe_mark.search(text)
            list(OpenAILLM._marks.finditer(text))
            assert time.perf_counter() - started < 0.5


@pytest.mark.parametrize(("event", "expected"), [
    ({"type": "error", "code": "insufficient_quota", "message": "secret detail", "param": None}, "ai_no_credit"),
    ({"type": "error", "error": {"code": "credit_balance_exhausted", "message": "secret detail"}}, "ai_no_credit"),
    ({"type": "error", "code": "rate_limit_exceeded", "message": "secret detail", "param": None}, "ai_busy"),
    ({"type": "error", "code": None, "message": "secret detail", "param": None}, "ai_unavailable"),
    ({"type": "response.failed", "response": {
        "id": "r", "object": "response", "created_at": 1, "model": "m", "output": [], "status": "failed",
        "error": {"code": "insufficient_quota", "message": "secret detail"}}}, "ai_no_credit"),
])
async def test_web_errors_inside_the_stream(web, event, expected):
    body = web_reply("Half", end=None) + f"event: {event['type']}\ndata: {json.dumps(event)}\n\n"
    with pytest.raises(AppError) as e:
        await told(web(lambda _: stream(body)))
    assert e.value.code == expected and "secret" not in e.value.message


async def test_web_note_without_a_title_or_address(web):
    text, rest = await told(web(lambda _: stream(web_reply("Fine.", annotations=[(None, "t"), (PAGE, None)]))))
    assert text == "Fine." and rest[:-1] == [WebCite("", "t", False), WebCite(PAGE, "", False)]


async def test_text_before_and_after_a_search_stays_apart(web):
    message = {"type": "message", "id": "m", "role": "assistant", "status": "in_progress", "content": []}
    added = {"type": "response.output_item.added", "output_index": 2, "sequence_number": 9, "item": message}
    body = f"event: {added['type']}\ndata: {json.dumps(added)}\n\n"
    text, _ = await told(web(lambda _: stream(body + web_reply("I will check.", end=None) + body + web_reply("Yes."))))
    assert text == "I will check.\n\nYes."
