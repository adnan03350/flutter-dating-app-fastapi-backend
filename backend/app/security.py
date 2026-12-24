import hashlib
import time
from collections import defaultdict, deque
from datetime import date, datetime, timedelta, timezone

import bcrypt
import jwt
from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from .config import get_settings
from .db import get_db
from .models import Block, User

bearer = HTTPBearer(auto_error=False)


def hash_password(pw: str) -> str:
    return bcrypt.hashpw(pw.encode()[:72], bcrypt.gensalt()).decode()


def verify_password(pw: str, hashed: str) -> bool:
    try:
        return bcrypt.checkpw(pw.encode()[:72], hashed.encode())
    except ValueError:
        return False


def make_token(user_id: int) -> str:
    s = get_settings()
    exp = datetime.now(timezone.utc) + timedelta(minutes=s.jwt_ttl_minutes)
    return jwt.encode({"sub": str(user_id), "exp": exp}, s.jwt_secret, algorithm="HS256")


def decode_token(token: str) -> int:
    s = get_settings()
    try:
        return int(jwt.decode(token, s.jwt_secret, algorithms=["HS256"])["sub"])
    except (jwt.PyJWTError, KeyError, ValueError):
        raise HTTPException(401, "Invalid or expired token")


def age_from_dob(dob: date, today: date | None = None) -> int:
    today = today or date.today()
    return today.year - dob.year - ((today.month, today.day) < (dob.month, dob.day))


async def current_user(
    creds: HTTPAuthorizationCredentials | None = Depends(bearer),
    db: AsyncSession = Depends(get_db),
) -> User:
    if creds is None:
        raise HTTPException(401, "Not authenticated")
    uid = _resolve_uid(creds.credentials)
    user = await db.get(User, uid) if isinstance(uid, int) else None
    if user is None and isinstance(uid, str):  # firebase uid
        user = (await db.execute(select(User).where(User.firebase_uid == uid))).scalar_one_or_none()
    if user is None or user.status != "active":
        raise HTTPException(401, "Account unavailable")
    user.last_active_at = datetime.now(timezone.utc)
    return user


def _resolve_uid(token: str):
    s = get_settings()
    if s.auth_mode == "firebase":
        from google.auth.transport import requests as g_requests
        from google.oauth2 import id_token

        try:
            claims = id_token.verify_firebase_token(token, g_requests.Request(), audience=s.firebase_project_id)
        except Exception:
            raise HTTPException(401, "Invalid Firebase token")
        return claims["sub"]
    return decode_token(token)


def require_role(*roles: str):
    async def dep(user: User = Depends(current_user)) -> User:
        if user.role not in roles:
            raise HTTPException(403, "Insufficient role")
        return user

    return dep


async def blocked_between(db: AsyncSession, a: int, b: int) -> bool:
    q = select(Block.id).where(
        ((Block.blocker_id == a) & (Block.blocked_id == b)) | ((Block.blocker_id == b) & (Block.blocked_id == a))
    )
    return (await db.execute(q)).first() is not None


# ---- Rate limiting: Redis (shared across instances) when REDIS_URL is set, else in-process ----
_hits: dict[str, deque] = defaultdict(deque)
ENFORCE_IN_TESTS = False  # tests flip this to exercise the limiter
_redis = None


def _get_redis():
    global _redis
    url = get_settings().redis_url
    if not url:
        return None
    if _redis is None:
        import redis.asyncio as aioredis

        _redis = aioredis.from_url(url, decode_responses=True)
    return _redis


def set_redis_client(client) -> None:  # used by tests (fakeredis)
    global _redis
    _redis = client


def _client_ip(request: Request) -> str:
    if get_settings().trust_proxy:  # only behind a proxy you control
        fwd = request.headers.get("x-forwarded-for", "")
        if fwd:
            return fwd.split(",")[0].strip()
    return request.client.host if request.client else "?"


def rate_limit(name: str, limit: int, per_seconds: int):
    async def dep(request: Request):
        if get_settings().app_env == "test" and not ENFORCE_IN_TESTS:
            return
        auth = request.headers.get("authorization", "")
        ident = hashlib.sha256(auth.encode()).hexdigest()[:16] if auth else _client_ip(request)
        key = f"rl:{name}:{ident}"
        r = _get_redis()
        if r is not None:
            n = await r.incr(key)
            if n == 1:
                await r.expire(key, per_seconds)
            if n > limit:
                raise HTTPException(429, "Too many requests", headers={"Retry-After": str(per_seconds)})
            return
        q, t = _hits[key], time.monotonic()
        while q and q[0] < t - per_seconds:
            q.popleft()
        if len(q) >= limit:
            raise HTTPException(429, "Too many requests", headers={"Retry-After": str(per_seconds)})
        q.append(t)

    return dep
