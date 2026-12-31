"""Puts citation numbers into the streamed text and builds the list that the app shows under the answer."""

import re
from urllib.parse import urlsplit

from ..providers.llm import Cite, WebCite
from ..retrieval.search import Hit

_MARK = re.compile(r"\s?\[\d+\]")
_TRACKING = re.compile(r"(?<=[?&])utm_source=openai(?:&|(?=#|$))")  # OpenAI adds it to every link


class Citer:
    def __init__(self, hits: list[Hit]):
        self.hits = hits
        self.items: list[dict] = []
        self._numbers: dict[tuple[int, int, int] | str, int] = {}  # by passage, or by web address
        self._space = ""  # spaces at the end of the text so far: the number goes before them

    def text(self, text: str) -> str:
        text = self._space + text
        body = text.rstrip()
        self._space = text[len(body):]
        return body

    def cite(self, c: Cite) -> str:
        """The mark to add to the text, such as " [2]". The same passage keeps its number."""
        if not 0 <= c.source < len(self.hits):
            return ""
        hit = self.hits[c.source]
        lines = hit.content.split("\n")
        start, end = max(c.start, 0), min(c.end, len(lines))
        if start >= end:
            return ""
        key = (c.source, start, end)
        if key not in self._numbers:
            self._numbers[key] = len(self.items) + 1
            self.items.append({
                "number": self._numbers[key], "chunkId": hit.chunk_id, "documentId": hit.document_id,
                "documentName": hit.document_name, "page": hit.line_pages[start] if hit.line_pages else None,
                "heading": hit.heading, "quote": "\n".join(lines[start:end]),
            })
        return f" [{self._numbers[key]}]"

    def web(self, c: WebCite) -> str:
        """The same for a web page. The address comes from outside, so only a normal web address is used."""
        url = re.sub(r"[?&](?=#|$)", "", _TRACKING.sub("", c.url))
        try:
            parts = urlsplit(url)
            host = parts.hostname
        except ValueError:
            return ""
        if parts.scheme not in ("http", "https") or not host or len(url) > 2000:
            return ""
        title = " ".join(c.title.split())[:200] or host
        if url in self._numbers:
            if not c.inline:  # OpenAI's note has the page title. The link in the text often has only the site
                self.items[self._numbers[url] - 1]["documentName"] = title
                return ""
        else:
            self._numbers[url] = len(self.items) + 1
            self.items.append({"number": self._numbers[url], "chunkId": "", "documentId": "", "documentName": title,
                               "page": None, "heading": None, "quote": "", "url": url})
        return f" [{self._numbers[url]}]"


def without_marks(text: str) -> str:
    """Old answers go back to the model without "[1]", or it starts to write such marks itself."""
    return _MARK.sub("", text)
