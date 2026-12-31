"""PostgreSQL: the connection pool and the migration runner. Run migrations with `python -m app.db`."""

import asyncio

import asyncpg

from .config import BACKEND, settings

_pool: asyncpg.Pool | None = None


async def connect() -> None:
    global _pool
    # min_size=0: the server starts even while the database is down, and /health reports it.
    _pool = await asyncpg.create_pool(
        settings.database_url,
        min_size=0,
        max_size=10,
        timeout=10,  # for a new connection; Docker on Windows can pause for several seconds
        command_timeout=30,
        # Without this, filtering by user can return too few vector results (pgvector 0.8).
        server_settings={"hnsw.iterative_scan": "strict_order"},
    )


async def disconnect() -> None:
    if _pool:
        await _pool.close()


def pool() -> asyncpg.Pool:
    assert _pool, "db.connect() was not called"
    return _pool


async def migrate(url: str = settings.database_url) -> list[str]:
    conn = await asyncpg.connect(url, timeout=5)
    try:
        await conn.execute("SELECT pg_advisory_lock(727001)")
        await conn.execute("CREATE TABLE IF NOT EXISTS schema_migrations (name text PRIMARY KEY)")
        done = {r["name"] for r in await conn.fetch("SELECT name FROM schema_migrations")}
        new = [f for f in sorted((BACKEND / "migrations").glob("*.sql")) if f.name not in done]
        for file in new:
            async with conn.transaction():
                await conn.execute(file.read_text(encoding="utf-8"))
                await conn.execute("INSERT INTO schema_migrations VALUES ($1)", file.name)
        return [f.name for f in new]
    finally:
        await conn.close()


if __name__ == "__main__":
    print("applied:", asyncio.run(migrate()) or "nothing new")
