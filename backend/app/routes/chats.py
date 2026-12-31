import json
from collections.abc import AsyncIterator
from typing import Annotated, Literal

from fastapi import APIRouter, Path, Response
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field, field_validator

from .. import chatstore, db, usage
from ..auth import User
from ..config import settings
from ..errors import AppError
from ..generation import runs
from ..generation.answer import answer
from ..providers import models

router = APIRouter(prefix="/v1/chats")

ID = r"^[A-Za-z0-9_-]{8,64}$"
ChatId = Annotated[str, Path(pattern=ID)]


class Question(BaseModel):
    text: str = Field(max_length=settings.max_question_chars)
    clientMessageId: str = Field(pattern=ID)
    locale: str = Field(default="en", max_length=20)
    model: Literal["free", "paid"] | None = None  # None: the default of this server

    @field_validator("text")
    @classmethod
    def not_blank(cls, v: str) -> str:
        if not v.strip():
            raise ValueError("empty question")
        return v.strip()


async def _sse(events: AsyncIterator[tuple[str, dict]]) -> AsyncIterator[str]:
    async for name, data in events:
        yield f"event: {name}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"


async def _saved(message: dict) -> AsyncIterator[tuple[str, dict]]:
    yield "meta", {"messageId": message["messageId"]}
    yield "token", {"text": message["message"]}
    yield "citations", {"items": message.get("citations", [])}
    yield "done", {"status": message["status"]}


def _stream(events) -> StreamingResponse:
    return StreamingResponse(_sse(events), media_type="text/event-stream",
                             headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})


@router.post("/{chat_id}/messages")
async def ask(chat_id: ChatId, q: Question, uid: User):
    with runs.starting(uid, chat_id) as early:
        return await _ask(chat_id, q, uid, early)


async def _ask(chat_id: str, q: Question, uid: str, early: runs.Starting) -> StreamingResponse:
    # The path always starts with the caller's own ID, so another user's chat is simply "not found".
    chat = await chatstore.get_chat(uid, chat_id)
    answer_id = f"{q.clientMessageId}_a"

    asked = await chatstore.get_message(uid, chat_id, q.clientMessageId)
    if asked and asked.get("message") != q.text:
        raise AppError(409, "message_id_reused", "This message ID already belongs to another question.")

    # A retry of the same question: join the running answer, or replay the saved one.
    if run := runs.get(uid, chat_id):
        if run.message_id == answer_id:
            return _stream(run.events())
        raise AppError(409, "answer_in_progress", "Wait for the current answer, or stop it first.")
    saved = await chatstore.get_message(uid, chat_id, answer_id)
    if saved and saved.get("status") == "complete":
        return _stream(_saved(saved))

    model = models.choose(q.model)
    await usage.take_question(uid, model)
    # The awaits above let other requests in, so look again. There is no await between this and start().
    if runs.get(uid, chat_id):
        raise AppError(409, "answer_in_progress", "Wait for the current answer, or stop it first.")
    if early.stopped:
        raise AppError(409, "stopped", "You stopped this answer.")

    async def work(run: runs.Run) -> None:
        await answer(run, uid, chat_id, chat, q.clientMessageId, q.text, model)

    return _stream(runs.start(uid, chat_id, answer_id, work).events())


@router.post("/{chat_id}/stop", status_code=204)
async def stop(chat_id: ChatId, uid: User):
    await runs.cancel(uid, chat_id, stop=True)
    return Response(status_code=204)


@router.delete("/{chat_id}", status_code=204)
async def delete(chat_id: ChatId, uid: User):
    await runs.cancel(uid, chat_id, stop=False)
    await chatstore.delete_chat(uid, chat_id)
    await db.pool().execute("DELETE FROM query_logs WHERE user_id = $1 AND chat_id = $2", uid, chat_id)
    return Response(status_code=204)
