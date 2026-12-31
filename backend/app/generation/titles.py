"""A short chat title in the language of the question."""

from ..errors import AppError
from ..providers.llm import get_llm
from ..providers.spend import Usage

SYSTEM = (
    "Write a title for a chat that starts with the user's question. "
    "Use 3 to 6 words, in the same language as the question. "
    "Reply with the title only: no quotes, no final punctuation. Do not answer the question."
)


async def make_title(question: str, model: str | None = None) -> tuple[str, Usage | None]:
    fallback = " ".join(question.split())[:40].strip()
    try:
        title, usage = await get_llm(model).complete(SYSTEM, question)
    except AppError:
        return fallback, None
    title = " ".join(title.split()).strip("\"'“”«».؟?")
    return (title[:60].strip() if 0 < len(title) <= 80 else fallback), usage
