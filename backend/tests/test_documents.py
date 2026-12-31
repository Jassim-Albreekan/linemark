import asyncio
import uuid

import pytest
from conftest import Client
from test_ingestion import pdf, word_file, zip_with

from app import db
from app.config import settings
from app.errors import AppError
from app.ingestion import worker
from app.main import app
from app.providers.embeddings import get_embedder


async def upload(user, data, name="file.pdf"):
    return await user.post("/v1/documents", files={"file": (name, data)})


async def settled(user, document_id, seconds=15):
    for _ in range(int(seconds / 0.03)):
        d = (await user.get(f"/v1/documents/{document_id}")).json()
        if d["status"] in ("ready", "failed"):
            return d
        await asyncio.sleep(0.03)
    raise AssertionError(f"still {d['status']}")


async def ready(user, data, name="file.pdf"):
    r = await upload(user, data, name)
    assert r.status_code == 202, r.text
    d = await settled(user, r.json()["documentId"])
    assert d["status"] == "ready", d
    return d


@pytest.fixture(autouse=True)
async def quick_empty_queue(monkeypatch):
    await db.pool().execute("DELETE FROM documents")  # jobs that an earlier test left behind
    monkeypatch.setattr(settings, "job_retry_seconds", 0.05)
    monkeypatch.setattr(settings, "job_poll_seconds", 0.05)
    yield
    get_embedder().failures, get_embedder().delay = 0, 0.0


async def test_three_kinds_of_files_become_ready(user):
    ar, en, word = await asyncio.gather(
        ready(user, pdf("leave_ar"), "سياسة الإجازات.pdf"), ready(user, pdf("safety_en"), "safety.pdf"),
        ready(user, word_file(), "دليل.docx"))
    assert (ar["fileName"], ar["pageCount"]) == ("سياسة الإجازات.pdf", 2)
    assert (word["pageCount"], word["errorMessage"]) == (None, None)
    items = (await user.get("/v1/documents")).json()["items"]
    assert {i["id"] for i in items} == {ar["id"], en["id"], word["id"]}

    rows = await db.pool().fetch("SELECT * FROM chunks WHERE document_id = $1 ORDER BY chunk_index", uuid.UUID(ar["id"]))
    for r in rows:
        assert len(r["content"].split("\n")) == len(r["line_pages"])
        assert (r["page_start"], r["page_end"]) == (min(r["line_pages"]), max(r["line_pages"]))
        assert r["lang"] == "ar" and r["user_id"] == user.uid
    pages = {line: p for r in rows for line, p in zip(r["content"].split("\n"), r["line_pages"])}
    assert pages["إجازة الأمومة"] == 2 and pages["الإجازة السنوية"] == 1

    passage = (await user.get(f"/v1/chunks/{rows[0]['id']}")).json()
    assert "يحصل الموظف على ٢١ يوم عمل" in passage["content"] and passage["heading"] == "الإجازة السنوية"


@pytest.mark.parametrize("data, status, code", [
    (b"%PDF-1.7 fake", 422, "unreadable_file"),
    (b"\x89PNG\r\n\x1a\n\x00", 422, "unsupported_type"),
    (zip_with("a.txt", b"x"), 422, "unsupported_type"),
    (b"", 422, "empty_file"),
    (b"a" * (settings.max_file_bytes + 1), 413, "file_too_large"),
    (b"a" * (settings.max_file_bytes + 50_000), 413, "file_too_large"),
])
async def test_refused_at_upload(user, data, status, code):
    r = await upload(user, data)
    assert (r.status_code, r.json()["error"]["code"]) == (status, code)
    assert (await user.get("/v1/documents")).json() == {"items": []}


async def test_scanned_file_fails_with_a_clear_message(user):
    d = await settled(user, (await upload(user, pdf("scanned"))).json()["documentId"])
    assert (d["status"], d["errorMessage"]) == (
        "failed", "This looks like a scanned file, which is not supported yet.")


async def test_too_many_pages(user, monkeypatch):
    monkeypatch.setattr(settings, "max_pages", 1)
    assert (await upload(user, pdf("leave_ar"))).json()["error"]["code"] == "too_many_pages"


async def test_upload_without_a_file_or_size(user):
    r = await user.post("/v1/documents", data={"file": "text"})
    assert (r.status_code, r.json()["error"]["code"]) == (400, "invalid_request")

    async def endless():
        yield b"x"
    r = await user.post("/v1/documents", content=endless())
    assert r.json()["error"]["code"] == "length_required"


async def test_file_names_are_cleaned_and_never_used_as_paths(user):
    d = await ready(user, b"Some text.", "..\\..\\evil<b>.txt")
    assert d["fileName"] == "evil b .txt"
    assert {p.name for p in settings.upload_dir.iterdir()} >= {
        str(await db.pool().fetchval("SELECT storage_key FROM documents WHERE id = $1", uuid.UUID(d["id"])))}


async def test_same_file_twice_is_one_document(user, other):
    ids = [r.json()["documentId"] for r in await asyncio.gather(*(upload(user, b"Same text.", "a.txt") for _ in range(5)))]
    assert len(set(ids)) == 1
    files = len(list(settings.upload_dir.iterdir()))
    await upload(user, b"Same text.", "b.txt")
    assert len(list(settings.upload_dir.iterdir())) == files  # the extra copy is removed
    # Another user with the same file gets their own document.
    assert (await upload(other, b"Same text.", "a.txt")).json()["documentId"] != ids[0]


async def test_document_limit(user, monkeypatch):
    monkeypatch.setattr(settings, "max_documents_per_user", 3)
    codes = [r.status_code for r in await asyncio.gather(*(upload(user, f"Text {i}.".encode()) for i in range(6)))]
    assert sorted(codes) == [202] * 3 + [409] * 3


async def test_daily_cost_limit_stops_uploads_only_when_they_cost_money(user, monkeypatch):
    monkeypatch.setattr(settings, "daily_cost_limit_usd", 0)
    await ready(user, b"Free text.")  # wait, so it does not disturb the next test
    monkeypatch.setattr(settings, "free_llm", "")  # now uploads use the paid model
    assert (await upload(user, b"Text.")).json()["error"]["code"] == "daily_limit"


async def test_cost_limit_during_processing_fails_at_once_with_the_reason(user, monkeypatch):
    async def embed(texts):
        raise AppError(429, "daily_limit", "")
    monkeypatch.setattr(get_embedder(), "embed", embed)
    document_id = (await upload(user, b"Some text.")).json()["documentId"]
    d = {}
    while d.get("status") != "failed":
        await asyncio.sleep(0.02)
        d = (await user.get(f"/v1/documents/{document_id}")).json()
    assert d["errorCode"] == "daily_limit" and "tomorrow" in d["errorMessage"]


async def test_temporary_failure_is_retried(user):
    get_embedder().failures = 2
    d = await ready(user, b"Try again.", "a.txt")
    assert await db.pool().fetchval("SELECT attempts FROM documents WHERE id = $1", uuid.UUID(d["id"])) == 3


async def test_gives_up_after_three_attempts_then_a_new_upload_retries(user):
    get_embedder().failures = 3
    first = (await upload(user, b"Fails first.", "a.txt")).json()["documentId"]
    d = await settled(user, first)
    assert (d["status"], d["errorCode"]) == ("failed", "processing_failed")
    assert (await ready(user, b"Fails first.", "a.txt"))["id"] == first


async def test_job_of_a_server_that_died_is_finished_by_the_next_one(user):
    d = await ready(user, b"Crash test.", "a.txt")
    key = uuid.UUID(d["id"])
    # What a crash leaves behind: a locked job, no chunks, and nobody renewing the lock.
    await db.pool().execute("DELETE FROM chunks WHERE document_id = $1", key)
    await db.pool().execute(
        "UPDATE documents SET status = 'processing', attempts = 1, locked_at = now() - interval '61 seconds'"
        " WHERE id = $1", key)
    assert (await settled(user, d["id"]))["status"] == "ready"
    assert await db.pool().fetchval("SELECT count(*) FROM chunks WHERE document_id = $1", key) == 1


async def test_restart_during_processing(user):
    get_embedder().delay = 30
    document_id = (await upload(user, b"Restart test.", "a.txt")).json()["documentId"]
    while (await user.get(f"/v1/documents/{document_id}")).json()["status"] != "processing":
        await asyncio.sleep(0.02)
    job = next(t for t in asyncio.all_tasks() if t.get_coro().__qualname__ == "run")
    job.cancel()
    await asyncio.wait([job])
    assert (await user.get(f"/v1/documents/{document_id}")).json()["status"] == "queued"
    get_embedder().delay = 0.0
    app.state.jobs = asyncio.create_task(worker.run())
    assert (await settled(user, document_id))["status"] == "ready"


async def test_a_job_that_keeps_crashing_the_server_is_given_up(user):
    d = await ready(user, b"Poison.", "a.txt")
    await db.pool().execute("UPDATE documents SET status = 'processing', attempts = 3,"
                            " locked_at = now() - interval '61 seconds' WHERE id = $1", uuid.UUID(d["id"]))
    assert (await settled(user, d["id"]))["errorCode"] == "processing_failed"


async def test_delete_removes_file_chunks_and_record(user):
    d = await ready(user, b"Delete me.", "a.txt")
    key = await db.pool().fetchval("SELECT storage_key FROM documents WHERE id = $1", uuid.UUID(d["id"]))
    assert (await user.delete(f"/v1/documents/{d['id']}")).status_code == 204
    assert not (settings.upload_dir / key).exists()
    assert await db.pool().fetchval("SELECT count(*) FROM chunks WHERE document_id = $1", uuid.UUID(d["id"])) == 0
    assert (await user.get(f"/v1/documents/{d['id']}")).status_code == 404
    assert (await user.delete(f"/v1/documents/{d['id']}")).status_code == 404


async def test_delete_while_processing_leaves_nothing(user):
    get_embedder().delay = 0.4
    document_id = (await upload(user, b"Delete during work.", "a.txt")).json()["documentId"]
    while (await user.get(f"/v1/documents/{document_id}")).json()["status"] != "processing":
        await asyncio.sleep(0.02)
    await user.delete(f"/v1/documents/{document_id}")
    await asyncio.sleep(0.6)
    assert await db.pool().fetchval("SELECT count(*) FROM chunks WHERE document_id = $1", uuid.UUID(document_id)) == 0


async def test_other_users_see_nothing(user, other):
    d = await ready(user, b"Private text.", "a.txt")
    chunk = await db.pool().fetchval("SELECT id FROM chunks WHERE document_id = $1", uuid.UUID(d["id"]))
    assert (await other.get("/v1/documents")).json() == {"items": []}
    for method, path in [("GET", f"/v1/documents/{d['id']}"), ("DELETE", f"/v1/documents/{d['id']}"),
                         ("GET", f"/v1/chunks/{chunk}")]:
        assert (await other.request(method, path)).status_code == 404, path
    assert (await user.get(f"/v1/chunks/{chunk}")).status_code == 200


async def test_sign_in_is_needed():
    async with Client("x") as c:
        c.headers.pop("Authorization")
        for method, path in [("GET", "/v1/documents"), ("POST", "/v1/documents"), ("GET", f"/v1/chunks/{uuid.uuid4()}"),
                             ("GET", f"/v1/documents/{uuid.uuid4()}"), ("DELETE", f"/v1/documents/{uuid.uuid4()}")]:
            assert (await c.request(method, path)).status_code == 401
