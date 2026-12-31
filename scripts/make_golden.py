"""Writes what the Python code reads from the example files. The app's own code must give the same (test/read_file_test.dart).

    cd backend && uv run python ../scripts/make_golden.py
"""

import dataclasses
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "backend"))

from app.ingestion import extract
from app.ingestion.chunk import split
from app.ingestion.normalize import language, search_text

golden = {}
for path in sorted(p for p in (ROOT / "eval/documents").iterdir() if p.is_file()):
    read = extract.extract(path.read_bytes())
    golden[path.name] = {"pages": read.page_count, "passages": [dataclasses.asdict(c) for c in split(read.blocks)]}
texts = ["أُحِبُّ القهوةَ ـــ جدًّا ٣٫٥٪", "FL-250 costs 1,200.50 SAR", "ﻻ إله ﷲ ﬁne", "إجازة السنوية", "", "123", "Hello مرحبا"]
golden["_texts"] = [{"text": t, "search": search_text(t), "language": language(t)} for t in texts]
target = ROOT / "test/golden/passages.json"
target.parent.mkdir(exist_ok=True)
target.write_text(json.dumps(golden, ensure_ascii=False, indent=1), encoding="utf-8")
print({k: len(v["passages"]) for k, v in golden.items() if k != "_texts"})
