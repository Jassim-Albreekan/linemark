"""Chats and messages in Firestore. Only the server writes messages."""

import asyncio
from functools import lru_cache

from google.cloud import firestore

from .config import settings
from .errors import AppError

DEFAULT_TITLES = ("", "New chat", "First chat")  # "First chat" comes from the old version of the app


@lru_cache
def client() -> firestore.AsyncClient:
    return firestore.AsyncClient(project=settings.firebase_project)


def chat_ref(uid: str, chat_id: str):
    return client().document("users", uid, "chats", chat_id)


def _message_ref(uid: str, chat_id: str, message_id: str):
    return chat_ref(uid, chat_id).collection("messages").document(message_id)


async def get_chat(uid: str, chat_id: str) -> dict:
    snap = await chat_ref(uid, chat_id).get()
    if not snap.exists:
        raise AppError(404, "chat_not_found", "This chat does not exist any more.")
    return snap.to_dict()


async def get_message(uid: str, chat_id: str, message_id: str) -> dict | None:
    return (await _message_ref(uid, chat_id, message_id).get()).to_dict()


async def save_message(uid: str, chat_id: str, message: dict) -> bool:
    """Saves a message only if its chat still exists. Returns False when the chat was deleted."""

    @firestore.async_transactional
    async def run(tx) -> bool:
        if not (await chat_ref(uid, chat_id).get(transaction=tx)).exists:
            return False
        now = firestore.SERVER_TIMESTAMP
        tx.set(_message_ref(uid, chat_id, message["messageId"]), {**message, "sentTime": now})
        tx.update(chat_ref(uid, chat_id), {"lastmessageTime": now})
        return True

    return await run(client().transaction())


async def history(uid: str, chat_id: str, limit: int, skip: set[str]) -> list[dict]:
    """The last messages, oldest first, without the ones in `skip` and without failed answers."""
    query = (
        chat_ref(uid, chat_id).collection("messages")
        .order_by("sentTime", direction=firestore.Query.DESCENDING)
        .limit(limit + len(skip) + 4)
    )
    rows = [s.to_dict() async for s in query.stream()]
    rows = [m for m in rows if m.get("messageId") not in skip and m.get("message") and m.get("status") != "error"]
    return rows[:limit][::-1]


async def set_auto_title(uid: str, chat_id: str, title: str) -> None:
    """Never replaces a title that the user chose."""

    @firestore.async_transactional
    async def run(tx) -> None:
        snap = await chat_ref(uid, chat_id).get(transaction=tx)
        if snap.exists and needs_title(snap.to_dict()):
            tx.update(chat_ref(uid, chat_id), {"chatTitle": title, "titleSource": "auto"})

    await run(client().transaction())


def needs_title(chat: dict) -> bool:
    source = chat.get("titleSource")
    return source == "default" or (source is None and chat.get("chatTitle", "") in DEFAULT_TITLES)


async def delete_chat(uid: str, chat_id: str) -> None:
    # The messages go first, because Firestore does not delete them with the chat. If this fails, the chat is still
    # in the list and the user can try again.
    ref = chat_ref(uid, chat_id)
    await asyncio.wait_for(client().recursive_delete(ref.collection("messages")), timeout=60)
    await ref.delete()
    # From here on save_message() refuses to add to it, on any server. Remove what was saved in between.
    await asyncio.wait_for(client().recursive_delete(ref), timeout=60)
