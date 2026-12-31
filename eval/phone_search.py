"""Compares small search models for the phone, on the 40 tuning questions. They run in LM Studio.

    cd backend && uv run python ../eval/phone_search.py MODEL [MODEL ...] [--final]
"""

import json
import statistics
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "backend"))
sys.stdout.reconfigure(encoding="utf-8")
from app.ingestion.normalize import search_text

GEMMA = ("task: search result | query: {}", "title: {title} | text: {}")
PLAIN = ("{}", "{}")


def embed(model: str, texts: list[str]) -> list[list[float]]:
    body = json.dumps({"model": model, "input": texts}).encode()
    request = urllib.request.Request("http://127.0.0.1:1234/v1/embeddings", body, {"Content-Type": "application/json"})
    vectors = [d["embedding"] for d in json.load(urllib.request.urlopen(request, timeout=300))["data"]]
    return [[x / sum(y * y for y in v) ** 0.5 for x in v] for v in vectors]


final = "--final" in sys.argv
golden = json.loads((ROOT / "test/golden/passages.json").read_text(encoding="utf-8"))
passages = [(name, p["heading"], "\n".join(p["sentences"])) for name, d in golden.items() if name != "_texts" for p in d["passages"]]
rows = [json.loads(line) for line in (ROOT / "eval/questions.jsonl").read_text(encoding="utf-8").splitlines()]
rows = [q for q in rows if q["split"] == ("test" if final else "tune")]
for model in [a for a in sys.argv[1:] if not a.startswith("--")]:
    ask, tell = GEMMA if "gemma" in model.lower() else PLAIN
    texts = embed(model, [tell.format(text, title=heading or "none") for _, heading, text in passages])
    questions = embed(model, [ask.format(q["question"]) for q in rows])
    ranks, best = {}, {}
    for q, v in zip(rows, questions):
        scores = sorted(((sum(a * b for a, b in zip(v, t)), i) for i, t in enumerate(texts)), reverse=True)
        best.setdefault(q["type"], []).append(round(scores[0][0], 2))
        if q["type"] != "none":
            ranks[q["id"]] = next((n for n, (_, i) in enumerate(scores, 1) if passages[i][0] == q["document"]
                                   and search_text(q["evidence"]) in search_text(passages[i][2])), 999)
    share = lambda n, kind="": round(statistics.mean(r <= n for i, r in ranks.items() if i.startswith(kind)), 3)
    print(f"\n{model}: {len(texts[0])} numbers. Found in the first 6, 5, 4, 3, 2, 1: {[share(n) for n in (6, 5, 4, 3, 2, 1)]}.",
          {k: share(5, k) for k in ("ar", "en", "cross")}, "missed:", [i for i, r in ranks.items() if r > 6])
    for kind, values in best.items():
        print("  best score", kind, sorted(values))
