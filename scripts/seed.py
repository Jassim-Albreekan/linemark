"""Fills the local system with a test account, the demo company's documents and three sample chats.

Run after scripts/start.ps1:  cd backend; uv run python ../scripts/seed.py
Running it again changes nothing. It only works with the Firebase emulators.
"""

import asyncio
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "backend"))

import firebase_admin
import httpx
from firebase_admin import auth
from google.cloud import firestore

from app import chatstore
from app.config import settings

# The login for testing in the emulator. It exists only on this computer.
EMAIL, PASSWORD, UID, NAME = "demo@example.com", "demo-falcon-2027", "demo-user", "Demo User"

API = "http://127.0.0.1:8010"
DOCUMENTS = Path(__file__).resolve().parent.parent / "eval" / "documents"
CHATS = {
    "sample-leave": ["كم يوم إجازة سنوية أستحق؟", "وكم يمكنني ترحيل منها إلى السنة التالية؟"],
    "sample-forklift": ["How much can the FL-250 forklift lift?", "What does it cost per day?"],
    "sample-safety": ["What must I do after an accident in the yard?"],
}


def documents() -> list[Path]:
    return sorted(p for p in DOCUMENTS.iterdir() if p.is_file())


def make_account() -> None:
    if not settings.firebase_emulator:
        sys.exit("The seed script only works with the Firebase emulators.")
    app = firebase_admin.initialize_app(options={"projectId": settings.firebase_project}, name="seed")
    fields = {"email": EMAIL, "password": PASSWORD, "display_name": NAME, "email_verified": True}
    try:
        auth.update_user(UID, app=app, **fields)
    except auth.UserNotFoundError:
        auth.create_user(uid=UID, app=app, **fields)


def sign_in() -> str:
    """The same sign-in that the app uses. The emulator accepts any API key."""
    r = httpx.post(f"http://{settings.firebase_auth_emulator_host}/identitytoolkit.googleapis.com/v1/"
                   "accounts:signInWithPassword?key=emulator",
                   json={"email": EMAIL, "password": PASSWORD, "returnSecureToken": True})
    r.raise_for_status()
    return r.json()["idToken"]


def add_documents(api: httpx.Client) -> list[dict]:
    ids = []
    for path in documents():
        r = api.post("/v1/documents", files={"file": (path.name, path.read_bytes())})
        r.raise_for_status()
        ids.append(r.json()["documentId"])
    end = time.time() + 180
    while time.time() < end:
        items = [d for d in api.get("/v1/documents").json()["items"] if d["id"] in ids]
        if all(d["status"] in ("ready", "failed") for d in items):
            return items
        time.sleep(0.5)
    sys.exit("The documents are still not ready after 3 minutes. Look at .run/server.log")


async def add_chats(api: httpx.Client) -> None:
    user = chatstore.client().document("users", UID)
    if not (await user.get()).exists:
        await user.set({"userName": NAME, "userEmail": EMAIL, "userId": UID})
    for chat_id, questions in CHATS.items():
        ref = chatstore.chat_ref(UID, chat_id)
        if not (await ref.get()).exists:
            await ref.set({"chatId": chat_id, "chatTitle": "New chat", "titleSource": "default",
                           "createdAt": firestore.SERVER_TIMESTAMP, "lastmessageTime": firestore.SERVER_TIMESTAMP})
        for i, question in enumerate(questions):
            # The fixed message ID makes a second run replay the saved answer instead of asking again.
            for _ in range(60):
                r = await asyncio.to_thread(api.post, f"/v1/chats/{chat_id}/messages",
                                            json={"text": question, "clientMessageId": f"{chat_id}-{i}"})
                if r.status_code != 409:  # 409: the title of the last answer is still being written
                    break
                await asyncio.sleep(0.5)
            r.raise_for_status()
            last = r.text.strip().split("\n\n")[-1]
            if not last.startswith("event: done"):
                sys.exit(f"{chat_id}: {json.loads(last.split('data: ', 1)[1])['message']}")
        print(f"  chat {chat_id}: {len(questions)} questions")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    try:
        make_account()
        httpx.get(f"{API}/health", timeout=10).raise_for_status()
    except (httpx.HTTPError, auth.UnexpectedResponseError, OSError, firebase_admin.exceptions.FirebaseError):
        sys.exit("The server or the Firebase emulators are not running. Run scripts/start.ps1 first.")
    with httpx.Client(base_url=API, headers={"Authorization": f"Bearer {sign_in()}"}, timeout=180) as client:
        done = add_documents(client)
        for d in done:
            print(f"  {d['status']:7} {d['fileName']} {d['errorMessage'] or ''}")
        asyncio.run(add_chats(client))
    ready = sum(d["status"] == "ready" for d in done)
    print(f"{ready} of {len(done)} documents ready, {len(CHATS)} chats. The test login is in this file.")
    sys.exit(ready != len(done))
