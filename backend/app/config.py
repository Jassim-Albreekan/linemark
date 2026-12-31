"""All settings in one place. Values come from environment variables or backend/.env."""

import os
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND = Path(__file__).resolve().parent.parent


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=BACKEND / ".env", extra="ignore")

    database_url: str = "postgresql://aia:aia@127.0.0.1:5433/aia"

    # Firebase. Local runs use the emulators and a "demo-" project, which cannot reach a live one.
    firebase_project: str = "demo-aia"
    firebase_emulator: bool = True
    firestore_emulator_host: str = "127.0.0.1:8080"
    firebase_auth_emulator_host: str = "127.0.0.1:9099"

    # AI. The user picks "free" or "paid" for each question. The paid one needs a key.
    # A server without local models sets FREE_LLM to nothing. Then only the paid choice is left.
    free_llm: str = "local"  # local | fake
    free_embedder: str = "bge"  # bge | fake
    free_name: str = "Gemma 4"
    paid_llm: str = "openai"  # openai | anthropic | fake
    paid_embedder: str = "openai"  # openai | fake
    paid_name: str = "OpenAI GPT-6.1 Terra"
    paid_company: str = "OpenAI"
    openai_api_key: str = ""
    openai_answer_model: str = "gpt-6.1-terra"
    openai_small_model: str = "gpt-6-luna"  # titles and follow-up questions
    openai_effort: str = "none"  # no thinking: the first word comes sooner
    openai_max_tokens: int = 2000
    paid_web_search: bool = True  # the OpenAI model searches the internet when the documents are not enough
    web_searches_per_answer: int = 3
    web_tokens_per_search: int = 16_000  # a high guess, only to reserve money before the call
    # Only for PAID_LLM=anthropic
    anthropic_api_key: str = ""
    answer_model: str = "claude-sonnet-5-6"
    answer_effort: str = "low"
    answer_max_tokens: int = 6000  # thinking counts toward this
    small_model: str = "claude-haiku-5-5"
    local_llm_url: str = "http://127.0.0.1:1234/v1"  # LM Studio, or any server with the same API
    local_llm_model: str = "gemma-4-e4b-it"
    openai_embedding_model: str = "text-embedding-3-large"

    # Spending. The ledger file adds up every paid call and survives database resets.
    ai_budget_usd: float = 8.0
    ai_ledger_path: Path = BACKEND / "ai_ledger.jsonl"
    daily_cost_limit_usd: float = 3.0
    daily_cost_per_user_usd: float = 1.0

    # Limits
    max_file_bytes: int = 20 * 1024 * 1024
    max_pages: int = 300
    max_text_chars: int = 1_500_000
    max_unpacked_bytes: int = 60 * 1024 * 1024
    max_documents_per_user: int = 50
    read_seconds: float = 180  # one file may take this long to read
    read_memory_bytes: int = 2 * 1024**3
    max_question_chars: int = 2000
    questions_per_hour: int = 20

    # Documents
    upload_dir: Path = BACKEND / "uploads"
    chunk_tokens: int = 250
    chunk_overlap: int = 38
    chunk_min_fill: float = 0.25  # a heading starts a new chunk once the current one is this full
    job_lease_seconds: int = 60
    job_max_attempts: int = 3
    job_retry_seconds: float = 10
    job_poll_seconds: float = 5

    # Search. The choices come from the measurements in docs/DECISIONS.md.
    search_mode: str = "vector"  # vector | keyword | hybrid (use hybrid together with rerank)
    rerank: bool = False
    candidates: int = 30
    top_k: int = 6
    # Below this the documents "do not cover it". Empty: the value measured for the embedding model.
    min_similarity: float | None = None
    history_messages: int = 6


settings = Settings()

if settings.firebase_emulator:
    if not settings.firebase_project.startswith("demo-"):
        raise RuntimeError("Emulator mode needs a project name that starts with 'demo-'.")
    # The Google libraries read these from the environment.
    os.environ["FIRESTORE_EMULATOR_HOST"] = settings.firestore_emulator_host
    os.environ["FIREBASE_AUTH_EMULATOR_HOST"] = settings.firebase_auth_emulator_host
