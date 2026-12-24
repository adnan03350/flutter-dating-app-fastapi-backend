from contextlib import asynccontextmanager

import logging
import time
import uuid

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware

from . import db as dbmod
from .config import get_settings
from .routers import (admin, admin_moderation, auth, billing, chat, concierge, content, discovery, experiences, media, mystery,
                      nearby, profile, social, wallet)
from .services.entitlements import seed_flags, seed_plans


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = get_settings()
    engine = dbmod.engine()
    if engine.dialect.name == "postgresql":
        await dbmod.prepare_postgres(engine)
    if settings.app_env != "production":  # production uses Alembic migrations
        from . import models  # noqa: F401

        async with engine.begin() as conn:
            await conn.run_sync(dbmod.Base.metadata.create_all)
    async with dbmod.session_factory()() as session:
        await seed_plans(session)
        await seed_flags(session)
    yield


def create_app() -> FastAPI:
    app = FastAPI(title="VEO API", version="0.1.0", lifespan=lifespan)
    for r in (auth, profile, media, discovery, nearby, social, chat, concierge, mystery, experiences, content,
              wallet, billing, admin, admin_moderation):
        app.include_router(r.router)

    origins = [o.strip() for o in get_settings().cors_origins.split(",") if o.strip()]
    if origins:
        app.add_middleware(CORSMiddleware, allow_origins=origins, allow_credentials=False,
                           allow_methods=["*"], allow_headers=["Authorization", "Content-Type"])
    log = logging.getLogger("veo.access")

    @app.middleware("http")
    async def observe(request: Request, call_next):
        rid = request.headers.get("x-request-id") or uuid.uuid4().hex[:12]
        t = time.perf_counter()
        try:
            resp = await call_next(request)
        except Exception:
            log.exception("unhandled error rid=%s %s %s", rid, request.method, request.url.path)
            raise
        ms = (time.perf_counter() - t) * 1000
        # Log path only - never query strings (they can carry tokens/signatures).
        log.info("rid=%s %s %s -> %s %.0fms", rid, request.method, request.url.path, resp.status_code, ms)
        resp.headers["X-Request-ID"] = rid
        resp.headers["X-Content-Type-Options"] = "nosniff"
        resp.headers["Referrer-Policy"] = "no-referrer"
        resp.headers["Cache-Control"] = resp.headers.get("Cache-Control", "no-store")
        return resp

    if get_settings().sentry_dsn:  # error reporting - active only when a DSN is provided
        import sentry_sdk

        sentry_sdk.init(dsn=get_settings().sentry_dsn, traces_sample_rate=0.05, send_default_pii=False)

    @app.get("/health")
    async def health():
        return {"status": "ok"}

    return app


app = create_app()
