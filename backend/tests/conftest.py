"""The tests use a real PostgreSQL and the real Firestore emulator, each with its own test database.

Start both first: scripts/start.ps1 (or docker compose up -d, and firebase emulators:start).
The AI is always fake here, so the tests cost nothing.
"""

import asyncio
import base64
import json
import os
import tempfile
import time
import uuid
from pathlib import Path

DB = "postgresql://aia:aia@127.0.0.1:5433/"
TEST_DB = f"aia_test_{os.getpid()}"  # one per run, so test files can run side by side
TMP = Path(tempfile.mkdtemp(prefix="aia-test-"))
os.environ.update(
    DATABASE_URL=DB + TEST_DB,
    FIREBASE_PROJECT="demo-test",
    FIREBASE_EMULATOR="true",
    FREE_LLM="fake",
    FREE_EMBEDDER="fake",
    PAID_LLM="fake",
    PAID_EMBEDDER="fake",
    ANTHROPIC_API_KEY="",
    OPENAI_API_KEY="",
    AI_LEDGER_PATH=str(TMP / "ledger.jsonl"),
    UPLOAD_DIR=str(TMP / "uploads"),
    MIN_SIMILARITY="0",
    RERANK="false",
    SEARCH_MODE="hybrid",
)

import asyncpg
import httpx
import pytest

from app import chatstore, db
from app.config import settings
from app.main import app, lifespan
from app.providers.llm import get_llm


def token(uid: str, verified: bool = True, **claims) -> str:
    """The Firebase emulator accepts unsigned tokens, so the tests can make their own."""
    now = int(time.time())
    payload = {
        "iss": "https://securetoken.google.com/demo-test", "aud": "demo-test", "sub": uid, "user_id": uid,
        "auth_time": now, "iat": now, "exp": now + 3600, "email": f"{uid}@example.com",
        "email_verified": verified, "firebase": {"identities": {}, "sign_in_provider": "password"}, **claims,
    }
    parts = ({"alg": "none", "typ": "JWT"}, payload)
    return ".".join(base64.urlsafe_b64encode(json.dumps(p).encode()).rstrip(b"=").decode() for p in parts) + "."


@pytest.fixture(scope="session", autouse=True)
async def server():
    admin = await asyncpg.connect(DB + "postgres")
    await admin.execute(f"DROP DATABASE IF EXISTS {TEST_DB} WITH (FORCE)")
    await admin.execute(f"CREATE DATABASE {TEST_DB}")
    assert await db.migrate(settings.database_url), "migrations must run on an empty database"
    async with lifespan(app):
        yield
    await admin.execute(f"DROP DATABASE {TEST_DB} WITH (FORCE)")
    await admin.close()


@pytest.fixture(autouse=True)
def fresh_llm():
    llm = get_llm()
    llm.delay, llm.fail_after, llm.fail_complete = 0.0, None, False
    llm.calls.clear()
    return llm


class Client(httpx.AsyncClient):
    """An API client signed in as one user."""

    def __init__(self, uid: str):
        super().__init__(transport=httpx.ASGITransport(app=app, raise_app_exceptions=False),
                         base_url="http://test", headers={"Authorization": f"Bearer {token(uid)}"}, timeout=30)
        self.uid = uid

    async def new_chat(self, **fields) -> str:
        chat_id = str(uuid.uuid4())
        await chatstore.chat_ref(self.uid, chat_id).set({
            "chatId": chat_id, "chatTitle": "New chat", "titleSource": "default",
            "lastmessageTime": chatstore.firestore.SERVER_TIMESTAMP, **fields,
        })
        return chat_id

    async def ask(self, chat_id: str, text: str, message_id: str | None = None, **more):
        r = await self.post(f"/v1/chats/{chat_id}/messages",
                            json={"text": text, "clientMessageId": message_id or str(uuid.uuid4()), **more})
        return r, events(r.text)

    async def add_document(self, name: str, text: str | bytes) -> str:
        data = text.encode() if isinstance(text, str) else text
        r = await self.post("/v1/documents", files={"file": (name, data)})
        assert r.status_code == 202, r.text
        for _ in range(500):
            d = (await self.get(f"/v1/documents/{r.json()['documentId']}")).json()
            if d["status"] == "ready":
                return d["id"]
            assert d["status"] != "failed", d
            await asyncio.sleep(0.02)
        raise AssertionError("the document is still not ready")

    async def messages(self, chat_id: str) -> list[dict]:
        ref = chatstore.chat_ref(self.uid, chat_id).collection("messages").order_by("sentTime")
        return [s.to_dict() async for s in ref.stream()]


def events(body: str) -> list[tuple[str, dict]]:
    out = []
    for block in body.strip().split("\n\n"):
        lines = block.split("\n")
        if lines[0].startswith("event: "):
            out.append((lines[0][7:], json.loads(lines[1][6:])))
    return out


@pytest.fixture
async def user():
    async with Client(f"user-{uuid.uuid4().hex[:12]}") as c:
        yield c


@pytest.fixture
async def other():
    async with Client(f"other-{uuid.uuid4().hex[:12]}") as c:
        yield c
