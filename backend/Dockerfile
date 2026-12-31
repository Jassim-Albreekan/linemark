# The server for a cloud host. It offers only the paid model: the free local models are not included.
# Not deployed yet. Run one copy only: running answers are kept in memory (see docs/DECISIONS.md).
FROM python:3.13-slim
COPY --from=ghcr.io/astral-sh/uv:latest /uv /bin/uv
WORKDIR /srv
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-cache
COPY app app
COPY migrations migrations
RUN useradd --create-home aia && mkdir data && chown aia data
USER aia
# The emulator mode accepts sign-ins that anyone can make up, so it must be off here.
ENV PATH="/srv/.venv/bin:$PATH" PYTHONUNBUFFERED=1 FIREBASE_EMULATOR=false FREE_LLM= \
    UPLOAD_DIR=/srv/data/uploads AI_LEDGER_PATH=/srv/data/ai_ledger.jsonl
# Uploaded files and the record of AI costs. Mount a disk here, or both are lost with the container.
VOLUME /srv/data
EXPOSE 8010
CMD ["sh", "-c", "python -m app.db && exec uvicorn app.main:app --host 0.0.0.0 --port 8010 --workers 1"]
