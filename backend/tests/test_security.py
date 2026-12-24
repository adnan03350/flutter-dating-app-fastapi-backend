"""Security & privacy regression tests."""
import pytest

from app import security

pytestmark = pytest.mark.asyncio


@pytest.fixture
def limiter_on():
    security.ENFORCE_IN_TESTS = True
    security._hits.clear()
    yield
    security.ENFORCE_IN_TESTS = False
    security.set_redis_client(None)


async def test_login_is_rate_limited_in_process(client, H, limiter_on):
    await H.user("a@x.com")
    codes = [(await client.post("/auth/login", json={"email": "a@x.com", "password": "wrong-pass-1"})).status_code for _ in range(12)]
    assert codes[:10] == [401] * 10 and codes[10] == 429
    r = await client.post("/auth/login", json={"email": "a@x.com", "password": "wrong-pass-1"})
    assert r.headers["retry-after"] == "300"


async def test_rate_limit_is_shared_through_redis(client, H, limiter_on, monkeypatch):
    import fakeredis.aioredis

    from app.config import get_settings
    monkeypatch.setattr(get_settings(), "redis_url", "redis://fake")
    security.set_redis_client(fakeredis.aioredis.FakeRedis(decode_responses=True))
    await H.user("a@x.com")
    codes = [(await client.post("/auth/login", json={"email": "a@x.com", "password": "wrong-pass-1"})).status_code for _ in range(11)]
    assert codes[-1] == 429 and security._hits == {}  # counted in Redis, not in-process


async def test_security_headers_and_request_id(client):
    r = await client.get("/health", headers={"x-request-id": "abc123"})
    assert r.headers["x-request-id"] == "abc123"
    assert r.headers["x-content-type-options"] == "nosniff" and r.headers["cache-control"] == "no-store"


async def test_tampered_or_foreign_tokens_rejected(client, H):
    uid, h = await H.user("a@x.com")
    assert (await client.get("/me", headers={"Authorization": h["Authorization"] + "x"})).status_code == 401
    import jwt
    forged = jwt.encode({"sub": str(uid)}, "wrong-secret-wrong-secret-wrong-1", algorithm="HS256")
    assert (await client.get("/me", headers={"Authorization": f"Bearer {forged}"})).status_code == 401
    unsigned = jwt.encode({"sub": str(uid)}, None, algorithm="none")
    assert (await client.get("/me", headers={"Authorization": f"Bearer {unsigned}"})).status_code == 401


async def test_suspended_user_loses_access_immediately(client, H):
    uid, h = await H.user("a@x.com")
    _, hadmin = await H.user("root@x.com")
    from app import db as dbmod
    from app.models import User
    async with dbmod.session_factory()() as s:
        (await s.get(User, 2)).role = "admin"
        await s.commit()
    assert (await client.post(f"/admin/users/{uid}/status", json={"status": "suspended"}, headers=hadmin)).status_code == 200
    assert (await client.get("/me", headers=h)).status_code == 401
    assert (await client.post("/auth/login", json={"email": "a@x.com", "password": "password123"})).status_code == 403


async def test_no_endpoint_leaks_precise_location_or_private_fields(client, H):
    submitted = [(51.5074, -0.1278)] + [(51.508 + i * 0.001, -0.128) for i in range(3)]
    _, h1 = await H.user("v@x.com", gender=("man",), interested=("woman",), loc=submitted[0], nearby=True)
    for i in range(3):
        await H.user(f"n{i}@x.com", loc=submitted[i + 1], nearby=True)
    m = (await client.get("/nearby/map", headers=h1)).json()
    # No marker (or the map centre) may sit on top of a real submitted point.
    shown = [(i["marker"]["lat"], i["marker"]["lng"]) for i in m["items"]] + [(m["center"]["lat"], m["center"]["lng"])]
    assert len(shown) == 4
    for lat, lng in shown:
        assert all(abs(lat - a) > 1e-4 or abs(lng - b) > 1e-4 for a, b in submitted), (lat, lng)
    blob = (await client.get("/nearby/map", headers=h1)).text + (await client.get("/nearby/list", headers=h1)).text
    for forbidden in ("51.5074", "-0.1278", "email", "date_of_birth", "password", "selfie", "firebase", "cell_x"):
        assert forbidden not in blob, forbidden
    me = (await client.get("/me", headers=h1)).text
    assert "password" not in me and "hash" not in me


async def test_upload_size_limit_and_type_spoofing(client, H):
    from app.config import get_settings
    _, h = await H.user("a@x.com")
    big = b"\x89PNG\r\n\x1a\n" + b"0" * (get_settings().media_max_bytes + 10)
    r = await client.post("/media/upload", headers=h, data={"purpose": "profile"}, files={"file": ("a.png", big, "image/png")})
    assert r.status_code == 413
    # HTML disguised as an image is rejected by content sniffing.
    r = await client.post("/media/upload", headers=h, data={"purpose": "profile"}, files={"file": ("a.png", b"<script>alert(1)</script>", "image/png")})
    assert r.status_code == 415
    # Unknown purposes are rejected.
    r = await client.post("/media/upload", headers=h, data={"purpose": "../../x"}, files={"file": ("a.png", b"\x89PNG\r\n\x1a\n00", "image/png")})
    assert r.status_code == 422


async def test_sql_injection_like_input_is_inert(client, H):
    _, hadmin = await H.user("root@x.com")
    from app import db as dbmod
    from app.models import User
    async with dbmod.session_factory()() as s:
        (await s.get(User, 1)).role = "admin"
        await s.commit()
    r = await client.get("/admin/users", params={"q": "' OR 1=1; DROP TABLE users; --"}, headers=hadmin)
    assert r.status_code == 200 and r.json() == []
    assert (await client.get("/admin/users", headers=hadmin)).status_code == 200


async def test_signed_media_link_expires(client, H, monkeypatch):
    import time as _t

    from app.services import storage
    _, h = await H.user("a@x.com")
    r = await client.post("/media/upload", headers=h, data={"purpose": "profile"}, files={"file": ("a.png", b"\x89PNG\r\n\x1a\n00", "image/png")})
    url = r.json()["url"]
    assert (await client.get(url)).status_code == 200
    real = _t.time
    monkeypatch.setattr(storage.time, "time", lambda: real() + 3600)
    assert (await client.get(url)).status_code == 403
