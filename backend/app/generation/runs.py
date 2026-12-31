"""Answers in progress.

Each answer runs as its own task, separate from the phone's connection. If the phone goes offline, the
answer still finishes and is saved. A phone that asks again with the same message ID joins the same run.

Known limit: runs live in this process, so use one server process. For several, move them to Redis.
"""

import asyncio
from collections.abc import AsyncIterator, Awaitable, Callable, Iterator
from contextlib import contextmanager
from dataclasses import dataclass

Key = tuple[str, str]  # user ID, chat ID
_runs: dict[Key, "Run"] = {}


class Run:
    def __init__(self, message_id: str):
        self.message_id = message_id
        self.stopping = False  # True: the user pressed stop. A plain cancel means the chat was deleted.
        self.task: asyncio.Task | None = None
        self.closer: asyncio.Task | None = None
        self._events: list[tuple[str, dict]] = []
        self._changed = asyncio.Condition()
        self._closed = False

    async def emit(self, name: str, data: dict) -> None:
        async with self._changed:
            self._events.append((name, data))
            self._changed.notify_all()

    async def _close(self) -> None:
        async with self._changed:
            self._closed = True
            self._changed.notify_all()

    async def events(self) -> AsyncIterator[tuple[str, dict]]:
        """Every event from the beginning, then new ones as they happen."""
        seen = 0
        while True:
            async with self._changed:
                await self._changed.wait_for(lambda n=seen: len(self._events) > n or self._closed)
                new = self._events[seen:]
            if not new:
                return
            for event in new:
                yield event
            seen += len(new)


@dataclass
class Starting:
    """A question that was received but does not run yet. The user can already press stop."""

    stopped: bool = False


_starting: dict[Key, list[Starting]] = {}


@contextmanager
def starting(uid: str, chat_id: str) -> Iterator[Starting]:
    this, waiting = Starting(), _starting.setdefault((uid, chat_id), [])
    waiting.append(this)
    try:
        yield this
    finally:
        waiting.remove(this)
        if not waiting:
            _starting.pop((uid, chat_id), None)


def get(uid: str, chat_id: str) -> Run | None:
    return _runs.get((uid, chat_id))


def start(uid: str, chat_id: str, message_id: str, work: Callable[[Run], Awaitable[None]]) -> Run:
    key = (uid, chat_id)
    assert key not in _runs
    run = _runs[key] = Run(message_id)

    async def guarded():
        await work(run)

    def ended(_: asyncio.Task) -> None:
        # Not in a "finally" inside the task: a task that is cancelled before its first step never gets there.
        _runs.pop(key, None)
        run.closer = asyncio.create_task(run._close())

    run.task = asyncio.create_task(guarded())
    run.task.add_done_callback(ended)
    return run


async def cancel(uid: str, chat_id: str, *, stop: bool) -> bool:
    """stop=True keeps the text so far. stop=False throws it away. Waits until the run has ended."""
    for early in _starting.get((uid, chat_id), []):
        early.stopped = True
    run = get(uid, chat_id)
    if not run:
        return False
    if not run.task.cancelling():  # a second tap on stop must not interrupt the saving
        run.stopping = stop
        run.task.cancel()
    await asyncio.wait([run.task])
    return True


async def cancel_all() -> None:
    for uid, chat_id in list(_runs):
        await cancel(uid, chat_id, stop=True)
