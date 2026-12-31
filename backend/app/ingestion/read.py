"""Reads a file and splits it into passages, in a process of its own with a time limit.

Files come from users. A damaged or harmful one can be endlessly slow, or crash the PDF library. Here that ends
only its own process, never the server.
Known limit: memory is limited on Linux only. On Windows only the time limit helps.
"""

import asyncio
import dataclasses
import json
import sys

from ..config import BACKEND, settings
from . import extract
from .chunk import Chunk, split

_SETTINGS = {"max_pages", "max_text_chars", "max_unpacked_bytes", "chunk_tokens", "chunk_overlap", "chunk_min_fill"}


async def read(data: bytes) -> tuple[list[Chunk], int | None]:
    """Returns the passages and the number of pages. Raises BadFile if the file is the problem."""
    process = await asyncio.create_subprocess_exec(
        sys.executable, "-m", "app.ingestion.read", settings.model_dump_json(include=_SETTINGS), cwd=BACKEND,
        stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL)
    try:
        out, _ = await asyncio.wait_for(process.communicate(data), settings.read_seconds)
    except TimeoutError:
        raise extract.BadFile("too_long") from None
    finally:
        if process.returncode is None:  # too slow, or the server is stopping
            process.kill()
            await process.wait()
    if process.returncode:
        raise RuntimeError("the reading process crashed")
    result = json.loads(out)
    if "error" in result:
        raise extract.BadFile(result["error"])
    return [Chunk(**c) for c in result["chunks"]], result["pages"]


def _main() -> None:
    for name, value in json.loads(sys.argv[1]).items():
        setattr(settings, name, value)
    if sys.platform == "linux":
        import resource
        resource.setrlimit(resource.RLIMIT_AS, (settings.read_memory_bytes, settings.read_memory_bytes))
    try:
        extracted = extract.extract(sys.stdin.buffer.read())
        result = {"chunks": [dataclasses.asdict(c) for c in split(extracted.blocks)], "pages": extracted.page_count}
    except extract.BadFile as e:
        result = {"error": e.code}
    sys.stdout.buffer.write(json.dumps(result).encode())


if __name__ == "__main__":
    _main()
