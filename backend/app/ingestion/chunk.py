"""Splits a document into passages: whole sentences, about `chunk_tokens` long, with a small overlap."""

import re
from dataclasses import dataclass

from ..config import settings
from .extract import Block
from .normalize import language

_END = re.compile(r"(?<=[.!?؟؛])[\"'”»)\]]*\s+")
_NOT_AN_END = re.compile(
    r"^[\d٠-٩]{1,2}\.$|"  # "1." in front of a list item
    r"(?:^|[\s(])(?:e\.g|i\.e|etc|no|nos|mr|mrs|ms|dr|eng|vs|art|sec|fig|approx|[A-Z]|د|م|أ)\.$", re.IGNORECASE)


@dataclass
class Chunk:
    sentences: list[str]
    pages: list[int | None]
    heading: str | None

    @property
    def content(self) -> str:
        return "\n".join(self.sentences)

    @property
    def lang(self) -> str:
        return language(self.content)


def tokens(text: str) -> int:
    """A quick estimate: about 4 English letters or 2 Arabic letters per token."""
    ascii_chars = sum(c.isascii() for c in text)
    return ascii_chars // 4 + (len(text) - ascii_chars) // 2 + 1


def sentences(text: str) -> list[str]:
    text = text.strip()
    out: list[str] = []
    start = 0
    for m in _END.finditer(text):
        # "gate no. 3", "e.g. cables" and "1. Equipment" are not the end of a sentence. Look at the last letters
        # only: a text without real ends would otherwise be read again and again.
        tail = text[max(start, m.start() - 20):m.start()] + m[0].rstrip()
        if _NOT_AN_END.search(tail) or text[m.end():m.end() + 1].islower():
            continue
        out.append(text[start:m.end()].strip())
        start = m.end()
    out.append(text[start:].strip())
    return [piece for s in out if s for piece in _cut_long(s)]


def _cut_long(sentence: str) -> list[str]:
    """Text without punctuation can be endless. Cut it between words, so it still fits in a chunk."""
    limit = settings.chunk_tokens
    if tokens(sentence) <= limit:
        return [sentence]
    pieces, words = [], []
    for word in sentence.split():
        for part in (word[i:i + limit] for i in range(0, len(word), limit)):
            if words and tokens(" ".join([*words, part])) > limit:
                pieces.append(" ".join(words))
                words = []
            words.append(part)
    return [*pieces, " ".join(words)]


def split(blocks: list[Block]) -> list[Chunk]:
    chunks: list[Chunk] = []
    current = Chunk([], [], None)
    size = 0  # tokens in the current chunk
    fresh = 0  # sentences that are not overlap from the chunk before
    heading = None
    headings = {b.text for b in blocks if b.heading}

    def close(overlap: bool) -> None:
        nonlocal current, size, fresh
        if fresh:
            chunks.append(current)
        keep = 0
        if overlap:
            used = 0
            for s in reversed(current.sentences):
                used += tokens(s)
                if used > settings.chunk_overlap:
                    break
                keep += 1
        n = len(current.sentences) - keep
        current = Chunk(current.sentences[n:], current.pages[n:], heading)
        size = sum(map(tokens, current.sentences))
        fresh = 0

    for i, block in enumerate(blocks):
        if block.heading:
            heading = block.text
            # Start a new chunk at a heading, unless the current one is still tiny.
            if size >= settings.chunk_tokens * settings.chunk_min_fill:
                close(overlap=False)
        parts = [block.text] if block.heading and tokens(block.text) <= settings.chunk_tokens else sentences(block.text)
        # Keep a heading together with the text after it.
        ahead = tokens(sentences(blocks[i + 1].text)[0]) if block.heading and i + 1 < len(blocks) else 0
        for part in parts:
            if fresh and size + tokens(part) + ahead > settings.chunk_tokens:
                close(overlap=not block.heading)
                if size + tokens(part) > settings.chunk_tokens:  # the overlap would not leave enough room
                    current, size = Chunk([], [], heading), 0
            if not fresh or all(s in headings for s in current.sentences):
                current.heading = heading  # the section that the first real sentence belongs to
            current.sentences.append(part)
            current.pages.append(block.page)
            size += tokens(part)
            fresh += 1
    close(overlap=False)
    return chunks
