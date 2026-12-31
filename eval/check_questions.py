"""Checks questions.jsonl against the documents: every answer text must be in the named file, on the named page.
Run: cd backend; uv run python ../eval/check_questions.py"""

import json
import sys
from pathlib import Path

EVAL = Path(__file__).resolve().parent
sys.path.insert(0, str(EVAL.parent / "backend"))
from app.ingestion.extract import extract
from app.ingestion.normalize import search_text

sys.stdout.reconfigure(encoding="utf-8")
problems = 0
files = {}
for line in (EVAL / "questions.jsonl").read_text(encoding="utf-8").splitlines():
    q = json.loads(line)
    if q["type"] == "none":
        continue
    if q["document"] not in files:
        files[q["document"]] = extract((EVAL / "documents" / q["document"]).read_bytes()).blocks
    found = [b.page for b in files[q["document"]] if search_text(q["evidence"]) in search_text(b.text)]
    if found != [q["page"]]:
        problems += 1
        print(q["id"], q["question"], "expected page", q["page"], "found on", found)
print("problems:", problems)
sys.exit(problems > 0)
