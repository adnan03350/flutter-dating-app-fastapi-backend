import os

os.environ["APP_ENV"] = "test"
os.environ["DATABASE_URL"] = "sqlite+aiosqlite:///:memory:"
import tempfile as _t
os.environ["MEDIA_DIR"] = _t.mkdtemp(prefix="veo-media-")

import httpx  # noqa: E402
import pytest_asyncio  # noqa: E402

from app import db as dbmod  # noqa: E402
from app.main import create_app  # noqa: E402
from app.services.entitlements import seed_plans  # noqa: E402


_PG = {}


def _pg_url() -> str | None:
    """TEST_DB=postgres runs the whole suite against a real PostgreSQL 16 (+pgvector) via pgserver,
    or against TEST_DATABASE_URL (e.g. a postgis/postgis container in CI)."""
    if os.environ.get("TEST_DATABASE_URL"):
        return os.environ["TEST_DATABASE_URL"]
    if os.environ.get("TEST_DB") != "postgres":
        return None
    if "srv" not in _PG:
        import tempfile

        import pgserver

        _PG["dir"] = tempfile.mkdtemp()
        _PG["srv"] = pgserver.get_server(_PG["dir"])
    uri = _PG["srv"].get_uri()
    return uri.replace("postgresql://", "postgresql+asyncpg://", 1)


@pytest_asyncio.fixture
async def client():
    url = _pg_url() or "sqlite+aiosqlite:///:memory:"
    engine = dbmod.init_engine(url)
    from app import models  # noqa: F401

    if url.startswith("postgresql"):
        await dbmod.prepare_postgres(engine)
    async with engine.begin() as conn:
        if url.startswith("postgresql"):
            await conn.run_sync(dbmod.Base.metadata.drop_all)
        await conn.run_sync(dbmod.Base.metadata.create_all)
    async with dbmod.session_factory()() as s:
        await seed_plans(s)
    app = create_app()
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://t") as c:
        yield c
    await engine.dispose()


class Helper:
    def __init__(self, client):
        self.c = client

    async def user(self, email, *, name=None, dob="1995-01-01", gender=("woman",), interested=("man",),
                   intention="serious_relationship", interests=("travel", "hiking"), loc=None, nearby=False,
                   visibility=None, **profile):
        r = await self.c.post("/auth/register", json={"email": email, "password": "password123",
                                                       "date_of_birth": dob, "display_name": name or email.split("@")[0]})
        assert r.status_code == 200, r.text
        h = {"Authorization": f"Bearer {r.json()['token']}"}
        uid = r.json()["user_id"]
        ident = {"gender_identities": list(gender), "interested_in": list(interested)}
        if visibility:
            ident["visibility"] = visibility
        assert (await self.c.patch("/me/identity", json=ident, headers=h)).status_code == 200
        body = {"relationship_intention": intention, "interests": list(interests), **profile}
        assert (await self.c.patch("/me/profile", json=body, headers=h)).status_code == 200
        assert (await self.c.post("/me/complete-onboarding", headers=h)).status_code == 200
        if loc:
            await self.c.put("/me/location", json={"lat": loc[0], "lng": loc[1]}, headers=h)
            if nearby:
                assert (await self.c.put("/me/nearby", json={"enabled": True}, headers=h)).status_code == 200
        return uid, h


import pytest_asyncio as _pa  # noqa: E402


@_pa.fixture
async def H(client):
    return Helper(client)
