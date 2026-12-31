"""firestore.rules, tested through the emulator the same way the app would write."""

import base64
import uuid

import httpx
import pytest
from conftest import token

from app.config import BACKEND, settings

ROOT = f"http://{settings.firestore_emulator_host}"
DOCS = "projects/demo-test/databases/(default)/documents"


@pytest.fixture(scope="session", autouse=True)
def server():
    """The rules need only the Firestore emulator, not the old server and its database (conftest.py)."""


@pytest.fixture(scope="module", autouse=True)
def rules():
    content = (BACKEND.parent / "firestore.rules").read_text(encoding="utf-8")
    r = httpx.put(f"{ROOT}/emulator/v1/projects/demo-test:securityRules",
                  json={"rules": {"files": [{"name": "security.rules", "content": content}]}})
    r.raise_for_status()


def value(v):
    if isinstance(v, bool):
        return {"booleanValue": v}
    if isinstance(v, int):
        return {"integerValue": str(v)}
    if v is None:
        return {"nullValue": None}
    if isinstance(v, bytes):
        return {"bytesValue": base64.b64encode(v).decode()}
    if isinstance(v, list):
        return {"arrayValue": {"values": [value(x) for x in v]}}
    return {"stringValue": v}


class App:
    """The Flutter app of one user, or of nobody."""

    def __init__(self, uid=None, verified=True):
        self.uid = uid
        self.http = httpx.Client(base_url=f"{ROOT}/v1/", timeout=10,
                                 headers={"Authorization": f"Bearer {token(uid, verified)}"} if uid else {})

    def write(self, path, data, *, times=(), update=False) -> int:
        w = {"update": {"name": f"{DOCS}/{path}", "fields": {k: value(v) for k, v in data.items()}},
             "updateTransforms": [{"fieldPath": t, "setToServerValue": "REQUEST_TIME"} for t in times]}
        if update:
            w |= {"updateMask": {"fieldPaths": list(data)}, "currentDocument": {"exists": True}}
        return self.http.post(f"{DOCS}:commit", json={"writes": [w]}).status_code

    def delete(self, path) -> int:
        return self.http.post(f"{DOCS}:commit", json={"writes": [{"delete": f"{DOCS}/{path}"}]}).status_code

    def read(self, path) -> int:
        return self.http.get(f"{DOCS}/{path}").status_code

    def new_chat(self, uid=None, **changes) -> tuple[int, str]:
        chat_id = str(uuid.uuid4())
        path = f"users/{uid or self.uid}/chats/{chat_id}"
        data = {"chatId": chat_id, "chatTitle": "New chat", "titleSource": "default", **changes}
        return self.write(path, data, times=("lastmessageTime", "createdAt")), path


@pytest.fixture
def ali():
    return App(f"ali-{uuid.uuid4().hex[:8]}")


@pytest.fixture
def sara():
    return App(f"sara-{uuid.uuid4().hex[:8]}")


MESSAGE = {"messageId": "m1", "message": "Hello", "isSentByMe": True, "status": "complete", "citations": []}
DOCUMENT = {"fileName": "HR.pdf", "pageCount": 3, "passageCount": 1, "parts": 1, "embedder": "gemma"}
PART = {"passages": "[]", "vectors": b"123"}


def test_own_chat(ali):
    status, chat = ali.new_chat()
    assert status == 200 and ali.read(chat) == 200
    assert ali.new_chat(documentIds=["a", "b"])[0] == 200
    assert ali.write(chat, {"chatTitle": "عقود الإيجار", "titleSource": "user"}, update=True) == 200
    assert ali.write(chat, {"documentIds": ["x"]}, update=True) == 200


def test_other_users_and_guests_see_nothing(ali, sara):
    _, chat = ali.new_chat()
    for stranger in (sara, App()):
        assert stranger.read(chat) == 403
        assert stranger.read(f"users/{ali.uid}") == 403
        assert stranger.read(f"{chat}/messages/m1") == 403
        assert stranger.read(f"users/{ali.uid}/chats") == 403
        assert stranger.write(chat, {"chatTitle": "x", "titleSource": "user"}, update=True) == 403
        assert stranger.new_chat(uid=ali.uid)[0] == 403


def test_own_messages(ali):
    _, chat = ali.new_chat()
    path = f"{chat}/messages/m1"
    assert ali.write(path, MESSAGE, times=("sentTime",)) == 200
    assert ali.write(path, {**MESSAGE, "status": "stopped"}, times=("sentTime",)) == 200, "a retry"
    assert ali.write(path, {**MESSAGE, "errorCode": "no_documents"}, times=("sentTime",)) == 200
    for model in ("free", "online", "paid"):
        assert ali.write(path, {**MESSAGE, "model": model}, times=("sentTime",)) == 200
    assert ali.write(chat, {}, times=("lastmessageTime",), update=True) == 200
    assert ali.read(path) == 200
    assert ali.delete(path) == 200
    assert ali.delete(chat) == 200


def test_own_documents(ali):
    path = f"users/{ali.uid}/documents/d1"
    assert ali.write(path, DOCUMENT, times=("createdAt",)) == 200
    assert ali.write(f"users/{ali.uid}/documents/d2", {**DOCUMENT, "pageCount": None}, times=("createdAt",)) == 200
    assert ali.write(f"{path}/parts/0", PART) == 200
    assert ali.read(path) == ali.read(f"{path}/parts/0") == 200
    assert ali.write(path, {"fileName": "New.pdf"}, update=True) == 403
    assert ali.write(f"{path}/parts/0", PART) == 403, "parts never change"
    assert ali.delete(f"{path}/parts/0") == ali.delete(path) == 200


def test_strangers_cannot_touch_messages_and_documents(ali, sara):
    _, chat = ali.new_chat()
    document = f"users/{ali.uid}/documents/d1"
    ali.write(f"{chat}/messages/m1", MESSAGE, times=("sentTime",))
    ali.write(document, DOCUMENT, times=("createdAt",))
    ali.write(f"{document}/parts/0", PART)
    for stranger in (sara, App()):
        assert stranger.write(f"{chat}/messages/m2", {**MESSAGE, "messageId": "m2"}, times=("sentTime",)) == 403
        assert stranger.write(chat, {}, times=("lastmessageTime",), update=True) == 403
        assert stranger.write(f"users/{ali.uid}/documents/d2", DOCUMENT, times=("createdAt",)) == 403
        assert stranger.write(f"{document}/parts/1", PART) == 403
        for path in (f"{chat}/messages/m1", chat, document, f"{document}/parts/0"):
            assert stranger.read(path) == stranger.delete(path) == 403
        assert stranger.read(f"users/{ali.uid}/documents") == 403


@pytest.mark.parametrize("changes", [
    {"messageId": "other"}, {"message": 5}, {"message": "x" * 20_001}, {"isSentByMe": "yes"}, {"status": "error"},
    {"citations": "none"}, {"citations": [1] * 201}, {"errorCode": "x" * 51}, {"model": "other"}, {"extra": "field"}])
def test_bad_messages(ali, changes):
    _, chat = ali.new_chat()
    assert ali.write(f"{chat}/messages/m1", {**MESSAGE, **changes}, times=("sentTime",)) == 403
    assert ali.write(f"{chat}/messages/m1", MESSAGE) == 403, "the time comes from the server"


@pytest.mark.parametrize("changes", [
    {"fileName": ""}, {"fileName": "x" * 201}, {"pageCount": "3"}, {"passageCount": "1"}, {"parts": 0},
    {"parts": 201}, {"embedder": 1}, {"extra": "field"}])
def test_bad_documents(ali, changes):
    assert ali.write(f"users/{ali.uid}/documents/d1", {**DOCUMENT, **changes}, times=("createdAt",)) == 403
    assert ali.write(f"users/{ali.uid}/documents/d1", DOCUMENT) == 403, "the time comes from the server"
    assert ali.write(f"users/{ali.uid}/documents/d1/parts/0", {**PART, "extra": 1}) == 403
    assert ali.write(f"users/{ali.uid}/documents/d1/parts/0", {**PART, "vectors": "text"}) == 403


def test_an_email_that_is_not_verified_can_only_make_a_profile():
    app = App(f"new-{uuid.uuid4().hex[:8]}", verified=False)
    assert app.write(f"users/{app.uid}", {"userId": app.uid, "userName": "New", "userEmail": "n@example.com"}) == 200
    assert app.new_chat()[0] == 403
    assert app.write(f"users/{app.uid}/documents/d1", DOCUMENT, times=("createdAt",)) == 403
    assert app.read(f"users/{app.uid}/chats") == app.read(f"users/{app.uid}/documents") == 403


def test_nothing_is_saved_without_what_it_belongs_to(ali):
    assert ali.write(f"users/{ali.uid}/chats/none/messages/m1", MESSAGE, times=("sentTime",)) == 403
    assert ali.write(f"users/{ali.uid}/documents/none/parts/0", PART) == 403
    path = f"users/{ali.uid}/documents/d1"
    assert ali.write(path, {**DOCUMENT, "parts": 2}, times=("createdAt",)) == 200
    for name in ("2", "x", "01", "-1"):
        assert ali.write(f"{path}/parts/{name}", PART) == 403, name
    assert ali.write(f"{path}/parts/1", PART) == 200


@pytest.mark.parametrize("parts", [1, 40, 200])
def test_a_whole_document_is_saved_in_one_step(ali, parts):
    """As the app does it: the parts come first. The rules look up the document for each part."""
    path = f"{DOCS}/users/{ali.uid}/documents/d9"
    def fields(d): return {k: value(v) for k, v in d.items()}
    writes = [{"update": {"name": f"{path}/parts/{i}", "fields": fields(PART)}} for i in range(parts)]
    writes += [{"update": {"name": path, "fields": fields({**DOCUMENT, "parts": parts})},
               "updateTransforms": [{"fieldPath": "createdAt", "setToServerValue": "REQUEST_TIME"}]}]
    assert ali.http.post(f"{DOCS}:commit", json={"writes": writes}).status_code == 200


def test_the_ai_never_replaces_a_title_of_the_user(ali):
    _, chat = ali.new_chat()
    assert ali.write(chat, {"chatTitle": "From the AI", "titleSource": "auto"}, update=True) == 200
    assert ali.write(chat, {"chatTitle": "Mine", "titleSource": "user"}, update=True) == 200
    assert ali.write(chat, {"chatTitle": "From the AI", "titleSource": "auto"}, update=True) == 403


@pytest.mark.parametrize("changes", [
    {"chatTitle": ""}, {"chatTitle": "x" * 61}, {"chatTitle": 5}, {"titleSource": "auto"}, {"titleSource": "user"},
    {"extra": "field"}, {"chatId": "not-the-same"}, {"documentIds": ["d"] * 51}, {"documentIds": "all"},
])
def test_bad_new_chats(ali, changes):
    assert ali.new_chat(**changes)[0] == 403


@pytest.mark.parametrize("changes", [
    {"chatTitle": "x" * 61, "titleSource": "user"}, {"chatTitle": "ok", "titleSource": "default"},
    {"chatTitle": "x" * 61, "titleSource": "auto"}, {"chatTitle": "only the title"}, {"chatId": "new"}, {"documentIds": ["d"] * 51},
    {"chatTitle": "ok", "titleSource": "user", "admin": True},
])
def test_bad_updates(ali, changes):
    _, chat = ali.new_chat()
    assert ali.write(chat, changes, update=True) == 403


def test_profile(ali, sara):
    path = f"users/{ali.uid}"
    data = {"userId": ali.uid, "userName": "Ali", "userEmail": "ali@example.com"}
    assert sara.write(path, data) == 403
    assert ali.write(path, {**data, "role": "admin"}) == 403
    assert ali.write(path, {**data, "userId": sara.uid}) == 403
    assert ali.write(path, data) == 200
    assert ali.read(path) == 200
    assert ali.write(path, {"userName": "New"}, update=True) == 403
    assert ali.delete(path) == 403


def test_everything_else_is_denied(ali):
    for path in ("spending/everyone", f"spending/everyone/users/{ali.uid}", f"users/{ali.uid}/other/doc"):
        assert ali.read(path) == ali.write(path, {"today": 0}) == ali.delete(path) == 403
    assert ali.read("other/doc") == 403
    assert ali.write("other/doc", {"a": "b"}) == 403
