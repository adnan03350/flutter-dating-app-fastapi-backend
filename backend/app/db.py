from collections.abc import AsyncIterator

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.orm import DeclarativeBase

from .config import get_settings


class Base(DeclarativeBase):
    pass


_engine = None
_sessionmaker = None


def init_engine(url: str | None = None):
    global _engine, _sessionmaker
    url = url or get_settings().database_url
    kwargs = {}
    if url.startswith("sqlite") and ":memory:" in url:
        from sqlalchemy.pool import StaticPool

        kwargs = {"poolclass": StaticPool, "connect_args": {"check_same_thread": False}}
    _engine = create_async_engine(url, pool_pre_ping=True, **kwargs) if url.startswith("postgresql") else create_async_engine(url, **kwargs)
    _sessionmaker = async_sessionmaker(_engine, expire_on_commit=False)
    return _engine


def engine():
    return _engine or init_engine()


async def get_db() -> AsyncIterator[AsyncSession]:
    if _sessionmaker is None:
        init_engine()
    async with _sessionmaker() as session:
        yield session


def session_factory():
    if _sessionmaker is None:
        init_engine()
    return _sessionmaker


async def prepare_postgres(engine) -> dict:
    """Enable extensions. pgvector is required; PostGIS is enabled when the server provides it."""
    from sqlalchemy import text

    status = {}
    async with engine.begin() as conn:
        await conn.execute(text("CREATE EXTENSION IF NOT EXISTS vector"))
        status["vector"] = True
        avail = (await conn.execute(text("SELECT 1 FROM pg_available_extensions WHERE name='postgis'"))).first()
        if avail:
            await conn.execute(text("CREATE EXTENSION IF NOT EXISTS postgis"))
        status["postgis"] = bool(avail)
    await engine.dispose()  # drop pooled connections created before the vector type existed
    return status
