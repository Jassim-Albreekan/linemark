"""The language model behind a small interface: a free local one, OpenAI, Claude, or a fake one for tests."""

import asyncio
import json
import re
import time
from collections.abc import AsyncIterator
from dataclasses import dataclass
from functools import lru_cache
from typing import Protocol

import anthropic
import openai

from ..config import settings
from ..errors import AppError
from ..ingestion.normalize import language
from . import models, spend
from .embeddings import error_for, openai_error
from .spend import Usage


@dataclass
class Source:
    """One retrieved passage. Each sentence is a separate block, because a citation covers a whole block."""

    title: str
    sentences: list[str]


@dataclass
class Text:
    text: str


@dataclass
class Cite:
    source: int  # position in the list of sources
    start: int  # first cited sentence
    end: int  # one past the last cited sentence


@dataclass
class WebCite:
    url: str
    title: str
    inline: bool  # a link in the text. Otherwise only a note from OpenAI, which can repeat a link


Event = Text | Cite | WebCite | Usage  # Usage always comes last


class LLM(Protocol):
    web: bool  # can search the internet

    def stream_answer(
        self, system: str, history: list[dict], question: str, sources: list[Source]
    ) -> AsyncIterator[Event]: ...

    async def complete(self, system: str, prompt: str) -> tuple[str, Usage]: ...


def _user_error(e: anthropic.APIError) -> AppError:
    if isinstance(e, anthropic.AuthenticationError | anthropic.PermissionDeniedError):
        return AppError(503, "ai_not_configured", "The AI service is not set up on the server.")
    if isinstance(e, anthropic.RateLimitError):
        return AppError(503, "ai_busy", "The AI service is busy. Try again in a minute.")
    return AppError(503, "ai_unavailable", "The AI service is not available right now. Try again.")


_TOKENS_PER_SECOND = 100  # a high guess, for answers that were stopped


def _most_tokens(system: str, messages: list[dict]) -> int:
    """Never more tokens than characters."""
    return len(system) + len(json.dumps(messages, ensure_ascii=False))


class ClaudeLLM:
    web = False

    def __init__(self):
        if not settings.anthropic_api_key:
            raise AppError(503, "ai_not_configured", "The AI service is not set up on the server.")
        self.client = anthropic.AsyncAnthropic(api_key=settings.anthropic_api_key, timeout=90)

    async def stream_answer(self, system, history, question, sources):
        content = [
            {
                "type": "search_result",
                "source": f"passage-{i}",
                "title": s.title,
                "content": [{"type": "text", "text": t} for t in s.sentences],
                "citations": {"enabled": True},
            }
            for i, s in enumerate(sources)
        ]
        content.append({"type": "text", "text": question})
        messages = [*history, {"role": "user", "content": content}]
        model, most_output = settings.answer_model, settings.answer_max_tokens
        with spend.paid_call(model, _most_tokens(system, messages), most_output) as call:
            started = time.monotonic()
            try:
                async with self.client.messages.stream(
                    model=model, max_tokens=most_output, output_config={"effort": settings.answer_effort},
                    system=system, messages=messages,
                ) as stream:
                    cites: list[Cite] = []
                    try:
                        async for event in stream:
                            if event.type == "content_block_delta" and event.delta.type == "text_delta":
                                yield Text(event.delta.text)
                            elif event.type == "content_block_delta" and event.delta.type == "citations_delta":
                                c = event.delta.citation
                                if c.type == "search_result_location":
                                    cites.append(Cite(c.search_result_index, c.start_block_index, c.end_block_index))
                            elif event.type == "content_block_stop":
                                # After the text they support, so the number appears behind the sentence.
                                for cite in cites:
                                    yield cite
                                cites = []
                    finally:
                        # Also runs when the user stops the answer: those tokens are billed too.
                        try:
                            m = stream.current_message_snapshot
                            output = m.usage.output_tokens
                            if not m.stop_reason:
                                # The final count is missing and thinking is not shown, so estimate from the time.
                                seconds = time.monotonic() - started
                                output = max(output, min(most_output, round(seconds * _TOKENS_PER_SECOND)))
                            call.usage = Usage(model, m.usage.input_tokens, output)
                        except AssertionError:  # stopped before the first event: paid_call() counts the input
                            pass
                    reason = stream.current_message_snapshot.stop_reason
            except anthropic.APIError as e:
                raise _user_error(e) from e
        if reason == "refusal":
            raise AppError(502, "ai_refused", "The AI service declined to answer this question.")
        if reason == "max_tokens":
            raise AppError(502, "answer_too_long", "The answer was too long. Ask a narrower question.")
        yield call.usage

    async def complete(self, system, prompt):
        messages = [{"role": "user", "content": prompt}]
        with spend.paid_call(settings.small_model, _most_tokens(system, messages), 2000) as call:
            try:
                m = await self.client.messages.create(
                    model=settings.small_model, max_tokens=2000, output_config={"effort": "low"},
                    system=system, messages=messages)
            except anthropic.APIError as e:
                raise _user_error(e) from e
            call.usage = Usage(settings.small_model, m.usage.input_tokens, m.usage.output_tokens)
        return "".join(b.text for b in m.content if b.type == "text").strip(), call.usage


_URL = r"https?://[^\s()]+(?:\([^\s()]*\)[^\s()]*)*"
_TITLE = r'(?:\s+"[^"\n]*")?'
_LINK = re.compile(rf"\[([^\[\]\n]+)\]\(({_URL}){_TITLE}\)")  # [text](address) or [text](address "title")
_LINK_TEXT = rf"\[[^\[\]\n]+\]\({_URL}{_TITLE}\)"  # the same without groups, to build longer patterns
# Every space must fit in only one place, or the time doubles with every link.
_BETWEEN = r"\s*(?:[,;]\s*)?"


class LocalLLM:
    """A free model on this computer.

    It has no built-in citations. So every sentence gets a number, the model is asked to write that number
    after each fact, and the numbers are turned into citations here.
    """

    RULES = """

Each sentence of the search results starts with a number in brackets. After every fact you use, write the number \
of its sentence in brackets, like this: The office opens at 8:00 [3]. Use only numbers from the search results."""
    web = False
    _marks = re.compile(r"\s*\[(\d+(?:\s*[,،]\s*\d+)*)\]")
    _maybe_mark = re.compile(r"\s*(?:\[[\d\s,،]*)?$")  # the end of the text could be the start of a mark

    def __init__(self):
        self.model = f"local/{settings.local_llm_model}"
        self.client = openai.AsyncOpenAI(base_url=settings.local_llm_url, api_key="none", timeout=90, max_retries=1)

    async def _write(self, system: str, messages: list[dict], small: bool = False) -> AsyncIterator[str | Usage]:
        """Yields the text piece by piece, then the usage."""
        usage = Usage(self.model)
        try:
            async for part in await self.client.chat.completions.create(
                model=settings.local_llm_model, max_tokens=200 if small else 1200, temperature=0, stream=True,
                reasoning_effort="none",  # thinking would delay the first word by several seconds
                stream_options={"include_usage": True}, messages=[{"role": "system", "content": system}, *messages],
            ):
                if part.usage:
                    usage = Usage(self.model, part.usage.prompt_tokens, part.usage.completion_tokens)
                if part.choices and part.choices[0].delta.content:
                    yield part.choices[0].delta.content
        except openai.APIError as e:
            raise AppError(503, "ai_unavailable", "The AI service is not available right now. Try again.") from e
        yield usage

    async def stream_answer(self, system, history, question, sources):
        places = [(i, j) for i, s in enumerate(sources) for j in range(len(s.sentences))]
        numbered = iter(range(1, len(places) + 1))
        text = "\n\n".join(
            f"Search result from: {s.title}\n" + "\n".join(f"[{next(numbered)}] {t}" for t in s.sentences)
            for s in sources)
        if sources:
            system += self.RULES
            # A small model likes to answer in the language of the documents, so name the language.
            wanted = {"ar": "\n\nAnswer in Arabic.", "en": "\n\nAnswer in English."}.get(language(question), "")
            question = f"<search_results>\n{text}\n</search_results>\n\nQuestion: {question}{wanted}"
        usage, waiting, pages = None, "", []
        async for part in self._write(system, [*history, {"role": "user", "content": question}]):
            if isinstance(part, Usage):
                usage = part
                continue
            if isinstance(part, WebCite):
                pages.append(part)
            else:
                waiting += part
            keep = self._maybe_mark.search(waiting).start()
            for event in self._events(waiting[:keep], places):
                yield event
            waiting = waiting[keep:]
            if not waiting.strip():  # not in the middle of a link
                for page in pages:
                    yield page
                pages = []
        for event in [*self._events(waiting.rstrip(), places), *pages]:
            yield event
        yield usage

    def _events(self, text: str, places: list[tuple[int, int]]) -> list[Event]:
        """Splits text into plain text and the citations that its marks stand for."""
        events, at = [], 0
        for m in self._marks.finditer(text):
            if m.start() > at:
                events.append(Text(text[at:m.start()]))
            if m[1]:
                for n in dict.fromkeys(int(x) for x in re.findall(r"\d+", m[1])):
                    if 1 <= n <= len(places):
                        i, j = places[n - 1]
                        events.append(Cite(i, j, j + 1))
            else:
                events += [WebCite(url, title, True) for title, url in _LINK.findall(m[0])]
            at = m.end()
        if at < len(text):
            events.append(Text(text[at:]))
        return events

    async def complete(self, system, prompt):
        parts = [p async for p in self._write(system, [{"role": "user", "content": prompt}], small=True)]
        return "".join(parts[:-1]).strip(), parts[-1]


class OpenAILLM(LocalLLM):
    """The paid model. The citations work in the same way as for the local one.

    With internet it uses the Responses API. That API writes links into the text, alone or as a list in
    round brackets: ([a.com](https://a.com), [b.com](https://b.com)). They become citations too."""

    _marks = re.compile(
        r"\s*\[(\d+(?:\s*[,،]\s*\d+)*)\](?!\()"
        rf"|\s*\(\s*{_LINK_TEXT}(?:{_BETWEEN}{_LINK_TEXT})*\s*\)|\s*{_LINK_TEXT}")
    _maybe_mark = re.compile(
        rf"\s*(?:\(\s*(?:{_LINK_TEXT}{_BETWEEN})*)?"
        r'(?:\[[^\[\]\n]*(?:\](?:\(\S*(?:\s+(?:"[^"\n]*"?)?)?)?)?)?$')

    def __init__(self):
        if not settings.openai_api_key:
            raise AppError(503, "ai_not_configured", "The AI service is not set up on the server.")
        self.model = settings.openai_answer_model
        self.web = settings.paid_web_search
        self.client = openai.AsyncOpenAI(api_key=settings.openai_api_key, timeout=90)

    def _write(self, system, messages, small=False):
        return self._write_web(system, messages) if self.web and not small else self._write_chat(system, messages, small)

    async def _write_web(self, system, messages):
        known_input, most_output = _most_tokens(system, messages), settings.openai_max_tokens
        most_searches = settings.web_searches_per_answer
        searches, end, refused, wrote = 0, None, False, False
        with spend.paid_call(self.model, known_input + most_searches * settings.web_tokens_per_search,
                             most_output, most_searches) as call:
            started = time.monotonic()
            try:
                stream = await self.client.responses.create(
                    model=self.model, instructions=system, input=messages, stream=True, store=False,
                    tools=[{"type": "web_search", "search_context_size": "low"}], max_tool_calls=most_searches,
                    max_output_tokens=most_output, reasoning={"effort": settings.openai_effort})
                try:
                    async for event in stream:
                        if event.type == "response.output_text.delta":
                            wrote = True
                            yield event.delta
                        elif event.type == "response.output_text.annotation.added":
                            if event.annotation and event.annotation.type == "url_citation":
                                yield WebCite(event.annotation.url or "", event.annotation.title or "", False)
                        elif event.type == "response.output_item.added":
                            if event.item.type == "web_search_call":
                                searches += 1
                            elif event.item.type == "message" and wrote:
                                yield "\n\n"  # it can write something before a search, and the answer after it
                        elif event.type == "error":
                            raise error_for(event.code)
                        elif event.type == "response.refusal.delta":
                            refused = True
                        elif event.type in ("response.completed", "response.incomplete", "response.failed"):
                            end = event.response
                            if end.usage:
                                call.usage = Usage(self.model, end.usage.input_tokens, end.usage.output_tokens, searches)
                finally:
                    if not call.usage:
                        # Stopped or cut off: OpenAI sends the numbers only at the end, so estimate.
                        seconds = time.monotonic() - started
                        call.usage = Usage(self.model, known_input + searches * settings.web_tokens_per_search,
                                           min(most_output, round(seconds * _TOKENS_PER_SECOND)), searches)
                    await stream.close()
            except openai.APIError as e:
                raise openai_error(e) from e
        why = end.incomplete_details.reason if end and end.incomplete_details else None
        if refused or why == "content_filter":
            raise AppError(502, "ai_refused", "The AI service declined to answer this question.")
        if why == "max_output_tokens":
            raise AppError(502, "answer_too_long", "The answer was too long. Ask a narrower question.")
        if not end or end.status != "completed":
            raise error_for(end.error.code if end and end.error else None)
        yield call.usage

    async def _write_chat(self, system, messages, small):
        model = settings.openai_small_model if small else self.model
        most_input, most_output, reason = _most_tokens(system, messages), settings.openai_max_tokens, None
        with spend.paid_call(model, most_input, most_output) as call:
            started = time.monotonic()
            try:
                stream = await self.client.chat.completions.create(
                    model=model, max_completion_tokens=most_output, reasoning_effort=settings.openai_effort,
                    stream=True, stream_options={"include_usage": True}, store=False,
                    messages=[{"role": "system", "content": system}, *messages])
                try:
                    async for part in stream:
                        if part.usage:
                            call.usage = Usage(model, part.usage.prompt_tokens, part.usage.completion_tokens)
                        if part.choices:
                            reason = part.choices[0].finish_reason or reason
                            if part.choices[0].delta.content:
                                yield part.choices[0].delta.content
                finally:
                    if not call.usage:
                        # Stopped or cut off: OpenAI sends the numbers only at the end, so estimate from the time.
                        seconds = time.monotonic() - started
                        call.usage = Usage(model, most_input, min(most_output, round(seconds * _TOKENS_PER_SECOND)))
                    await stream.close()
            except openai.APIError as e:
                raise openai_error(e) from e
        if reason == "content_filter":
            raise AppError(502, "ai_refused", "The AI service declined to answer this question.")
        if reason == "length" and not small:
            raise AppError(502, "answer_too_long", "The answer was too long. Ask a narrower question.")
        yield call.usage


class FakeLLM:
    """Costs nothing and always answers the same way. Used by the tests and the load test."""

    web = False

    def __init__(self, model: str = "local/fake"):
        self.model = model
        self.delay = 0.0
        self.fail_after: int | None = None  # raise after this many words
        self.fail_complete = False
        self.calls: list[dict] = []

    async def stream_answer(self, system, history, question, sources):
        self.calls.append({"system": system, "history": history, "question": question, "sources": sources})
        cite = None
        if sources:
            words = set(re.findall(r"\w+", question.lower()))
            _, cite = max(
                ((len(words & set(re.findall(r"\w+", t.lower()))), Cite(i, j, j + 1))
                 for i, s in enumerate(sources) for j, t in enumerate(s.sentences)),
                key=lambda pair: pair[0],
            )
            answer = sources[cite.source].sentences[cite.start]
        else:
            answer = f"Fake answer to: {question}"
        for n, word in enumerate(re.findall(r"\S+\s*", answer)):
            if self.fail_after is not None and n >= self.fail_after:
                raise AppError(503, "ai_unavailable", "The AI service is not available right now. Try again.")
            await asyncio.sleep(self.delay)
            yield Text(word)
        if cite:
            yield cite
        yield Usage(self.model, 10, 5)

    async def complete(self, system, prompt):
        self.calls.append({"system": system, "prompt": prompt})
        if self.fail_complete:
            raise AppError(503, "ai_unavailable", "The AI service is not available right now. Try again.")
        last_line = prompt.strip().splitlines()[-1]
        return " ".join(last_line.split()[:6]), Usage(self.model, 5, 5)


def get_llm(model: str | None = None) -> LLM:
    """`model` is "free", "paid" or None for the default."""
    return _load(model or models.default())


@lru_cache
def _load(model: str) -> LLM:
    name = settings.free_llm if model == models.FREE else settings.paid_llm
    if name == "fake":
        return FakeLLM("local/fake" if model == models.FREE else "local/fake-paid")
    return {"local": LocalLLM, "openai": OpenAILLM, "anthropic": ClaudeLLM}[name]()
