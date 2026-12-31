"""Measures the search and the answers. Run after scripts/start.ps1:

    cd backend
    uv run python ../eval/run_eval.py search            # compares search settings on the 40 tuning questions
    uv run python ../eval/run_eval.py answers           # full answers on the 40 tuning questions
    uv run python ../eval/run_eval.py answers --final   # everything on the 20 questions kept aside

Results go to eval/results. The documents are loaded into their own database, "aia_eval".
"""

import argparse
import asyncio
import hashlib
import json
import os
import statistics
import sys
import time
from pathlib import Path

EVAL = Path(__file__).resolve().parent
sys.path.insert(0, str(EVAL.parent / "backend"))
os.environ["DATABASE_URL"] = "postgresql://aia:aia@127.0.0.1:5433/aia_eval"

import asyncpg

from app import db
from app.config import settings
from app.generation.answer import SYSTEM
from app.generation.cite import Citer
from app.ingestion import extract, worker
from app.ingestion.normalize import language, search_text
from app.providers import models, spend
from app.providers.embeddings import get_embedder
from app.providers.llm import Cite, Source, Text, get_llm
from app.providers.spend import Usage
from app.retrieval.search import Hit, covered, search

RESULTS = EVAL / "results"
SIZES = [250, 400]  # chunk sizes to compare, in tokens
TOP = 10


def questions(split: str) -> list[dict]:
    lines = (EVAL / "questions.jsonl").read_text(encoding="utf-8").splitlines()
    return [q for q in map(json.loads, lines) if q["split"] == split]


async def prepare(size: int) -> str:
    """Loads the documents with this chunk size, for a user of its own. Skips files that are already there."""
    user = f"eval-{size}"
    settings.chunk_tokens = size
    settings.chunk_overlap = round(size * 0.15)
    # Any change in the reading or splitting code makes the old passages useless.
    code = b"".join((EVAL.parent / "backend/app/ingestion" / f).read_bytes()
                    for f in ("extract.py", "chunk.py", "normalize.py"))
    model = get_embedder().model
    wanted = {}
    for path in sorted(p for p in (EVAL / "documents").iterdir() if p.is_file()):
        data = path.read_bytes()
        wanted[hashlib.sha256(data + code + model.encode()).hexdigest()] = (path.name, data)
    rows = await db.pool().fetch("SELECT sha256 FROM documents WHERE user_id = $1 AND status = 'ready'", user)
    if {r["sha256"] for r in rows} == set(wanted):
        return user
    await db.pool().execute("DELETE FROM documents WHERE user_id = $1", user)
    for key, (name, data) in wanted.items():
        job = await db.pool().fetchrow(
            "INSERT INTO documents (user_id, file_name, mime_type, storage_key, sha256, status, attempts, locked_at)"
            " VALUES ($1, $2, $3, '-', $4, 'processing', 1, now()) RETURNING *",
            user, name, extract.detect_type(data), key)
        await worker.ingest(job, data)
    return user


def is_right(q: dict, hit: Hit) -> bool:
    return hit.document_name == q["document"] and search_text(q["evidence"]) in search_text(hit.content)


def rank_of_right(q: dict, hits: list[Hit]) -> int | None:
    return next((i for i, h in enumerate(hits, 1) if is_right(q, h)), None)


def ms(values: list[float], percent: int) -> int:
    ordered = sorted(values)
    return round(1000 * ordered[min(len(ordered) - 1, round(percent / 100 * (len(ordered) - 1)))])


# ---------- search ----------

async def measure_search(qs: list[dict], size: int, mode: str, rerank: bool) -> dict:
    user = await prepare(size)
    settings.search_mode, settings.rerank, settings.top_k = mode, rerank, TOP
    await search(user, "warm up")
    ranks, times, best = {}, [], {}
    for q in qs:
        started = time.perf_counter()
        hits, _ = await search(user, q["question"])
        times.append(time.perf_counter() - started)
        best[q["id"]] = max((h.similarity for h in hits), default=0)
        if q["type"] != "none":
            ranks[q["id"]] = rank_of_right(q, hits)

    def recall(kind=None):
        chosen = [r for i, r in ranks.items() if kind is None or i.startswith(kind)]
        return round(sum(r is not None and r <= 5 for r in chosen) / len(chosen), 3)
    return {
        "chunk_tokens": size, "mode": mode, "rerank": rerank, "embeddings": get_embedder().model,
        "recall@5": recall(), "ar": recall("ar"), "en": recall("en"), "cross": recall("cross"),
        "mrr": round(statistics.mean(1 / r if r else 0 for r in ranks.values()), 3),
        "median_ms": ms(times, 50), "p95_ms": ms(times, 95),
        "missed": [i for i, r in ranks.items() if r is None or r > 5], "best_similarity": best,
    }


def search_table(rows: list[dict]) -> str:
    out = ["| Search | Chunk | Recall@5 | Arabic | English | Cross | MRR | Median | p95 |", "|---|---|---|---|---|---|---|---|---|"]
    for r in rows:
        name = {"hybrid": "both", "vector": "vector only", "keyword": "keyword only"}[r["mode"]]
        out.append(f"| {name}{' + reranker' * r['rerank']} | {r['chunk_tokens']} | {r['recall@5']:.3f} | {r['ar']:.2f} "
                   f"| {r['en']:.2f} | {r['cross']:.2f} | {r['mrr']:.3f} | {r['median_ms']} ms | {r['p95_ms']} ms |")
    return "\n".join(out)


async def run_search() -> None:
    qs = questions("tune")
    rows = []
    for size in SIZES:
        for mode, rerank in (("vector", False), ("keyword", False), ("hybrid", False), ("hybrid", True),
                             ("vector", True)):
            rows.append(await measure_search(qs, size, mode, rerank))
            print(rows[-1]["mode"], "rerank" * rerank, size, rows[-1]["recall@5"], rows[-1]["mrr"], rows[-1]["missed"])
    (RESULTS / "search.json").write_text(json.dumps(rows, ensure_ascii=False, indent=1), encoding="utf-8")
    text = (f"# Search results (draft)\n\n{len([q for q in qs if q['type'] != 'none'])} tuning questions with an answer. "
            f"Embeddings: {get_embedder().model}. No person has reviewed the questions yet.\n\n{search_table(rows)}\n")
    (RESULTS / "search.md").write_text(text, encoding="utf-8")
    print(text)
    by_type = {q["id"]: q["type"] for q in qs}
    best = rows[0]["best_similarity"]
    for group in ("ar", "en", "cross", "none"):
        print(group, sorted(round(s, 2) for i, s in best.items() if by_type[i] == group))


# ---------- answers ----------

async def one_answer(user: str, q: dict) -> dict:
    """The same steps as app/generation/answer.py, without the chat storage."""
    started = time.perf_counter()
    first = None
    hits, search_usage = await search(user, q["question"])
    text, citer, usage = "", Citer(hits), Usage("local/none")
    if covered(hits):
        sources = [Source(" - ".join(filter(None, (h.document_name, h.heading))), h.content.split("\n")) for h in hits]
        async for event in get_llm().stream_answer(SYSTEM, [], q["question"], sources):
            part = ""
            if isinstance(event, Text):
                part = citer.text(event.text)
            elif isinstance(event, Cite):
                part = citer.cite(event)
            elif isinstance(event, Usage):
                usage = event
            if part:
                first = first or time.perf_counter() - started
            text += part
    cited = {i["chunkId"] for i in citer.items}
    row = {**q, "answer_given": text or "(refused before the AI)", "citations": citer.items,
           "first_word_s": first, "total_s": time.perf_counter() - started,
           "tokens": [usage.input_tokens, usage.output_tokens], "cost_usd": usage.cost_usd + search_usage.cost_usd,
           "refused": not citer.items, "right_language": language(text) in ("other", language(q["question"]))}
    if q["type"] != "none":
        row["found"] = rank_of_right(q, hits) is not None
        row["cited_right"] = any(is_right(q, h) and h.chunk_id in cited for h in hits)
        row["quoted_right"] = any(search_text(q["evidence"]) in search_text(c["quote"]) for c in citer.items)
    return row


async def run_answers(final: bool) -> None:
    qs = questions("test" if final else "tune")
    name = "answers-final" if final else "answers-tuning"
    name += "-paid" * (models.default() == models.PAID)  # FREE_LLM= python run_eval.py ...
    name += "-reranker" * (settings.rerank and not final)
    chosen = (settings.search_mode, settings.rerank, settings.top_k, settings.chunk_tokens)
    extra = ""
    if final:
        row = await measure_search(qs, chosen[3], chosen[0], chosen[1])
        extra = "\n## Search on the same questions\n\n" + search_table([row]) + "\n"
        settings.search_mode, settings.rerank, settings.top_k, settings.chunk_tokens = chosen
    user = await prepare(settings.chunk_tokens)
    await search(user, "warm up")
    rows = [await one_answer(user, q) for q in qs]
    (RESULTS / f"{name}.json").write_text(json.dumps(rows, ensure_ascii=False, indent=1), encoding="utf-8")

    yes = [r for r in rows if r["type"] != "none"]
    no = [r for r in rows if r["type"] == "none"]
    firsts = [r["first_word_s"] for r in rows if r["first_word_s"]]
    totals = [r["total_s"] for r in rows]
    model = get_llm().model if hasattr(get_llm(), "model") else settings.answer_model
    text = f"""# Answer results, {"20 questions kept aside" if final else "40 tuning questions"} (draft)

Answers: `{model}`. Embeddings: `{get_embedder().model}`. Chunk size {settings.chunk_tokens}, search {settings.search_mode}{
' + reranker' * settings.rerank}, top {settings.top_k}, threshold {get_embedder().min_similarity}.
No person has reviewed the questions yet.

| Measure | Result |
|---|---|
| Right passage was found | {sum(r['found'] for r in yes)} of {len(yes)} |
| A citation points to the right passage | {sum(r['cited_right'] for r in yes)} of {len(yes)} |
| A citation quotes the exact sentence | {sum(r['quoted_right'] for r in yes)} of {len(yes)} |
| Answerable, but no cited answer (wrong refusal) | {sum(r['refused'] for r in yes)} of {len(yes)} |
| Unanswerable, and no cited answer (correct refusal) | {sum(r['refused'] for r in no)} of {len(no)} |
| Answered in the language of the question | {sum(r['right_language'] for r in rows)} of {len(rows)} |
| First word, median / p95 | {ms(firsts, 50)} ms / {ms(firsts, 95)} ms |
| Whole answer, median / p95 | {ms(totals, 50)} ms / {ms(totals, 95)} ms |
| Cost per question | ${statistics.mean(r['cost_usd'] for r in rows):.5f} |
{extra}"""
    (RESULTS / f"{name}.md").write_text(text, encoding="utf-8")
    print(text)
    for r in rows:
        ok = r["refused"] if r["type"] == "none" else r["quoted_right"]
        print("ok " if ok and r["right_language"] else "LOOK", r["id"], r["question"], "=>", r["answer_given"].replace("\n", " "),
              "| expected:", r.get("answer", "refusal"))


async def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("what", choices=["search", "answers"])
    p.add_argument("--final", action="store_true")
    args = p.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    RESULTS.mkdir(exist_ok=True)
    admin = await asyncpg.connect(settings.database_url.replace("aia_eval", "postgres"))
    if not await admin.fetchval("SELECT 1 FROM pg_database WHERE datname = 'aia_eval'"):
        await admin.execute("CREATE DATABASE aia_eval")
    await admin.close()
    await db.migrate()
    await db.connect()
    try:
        await (run_search() if args.what == "search" else run_answers(args.final))
    finally:
        await db.disconnect()
        print(f"Spent on AI so far: ${spend.spent():.4f}")


if __name__ == "__main__":
    asyncio.run(main())
