# The first RAG version, with a server

This is the version before the AI moved to the phone: FastAPI, PostgreSQL with pgvector, BGE-M3 for the search and Gemma on the
graphics card. **The app does not use it.** It stays because the search settings were measured here, and because the tests
of the Firestore rules are here.

What it has that the app does not: word search next to vector search, a reranker, and streaming that survives a lost connection. The
measurements in [DECISIONS.md](../docs/DECISIONS.md) explain why the app does without the first two.

`scripts/start.ps1` starts everything on Windows. It needs Docker, and LM Studio with the answer model.
