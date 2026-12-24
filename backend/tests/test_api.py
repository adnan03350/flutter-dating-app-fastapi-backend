import pytest

from app import db as dbmod
from app.models import PlanConfig, User

pytestmark = pytest.mark.asyncio

LOC = (51.5074, -0.1278)


async def test_under_18_rejected_and_18_accepted(client):
    from datetime import date
    today = date.today()
    young = today.replace(year=today.year - 17)
    r = await client.post("/auth/register", json={"email": "kid@x.com", "password": "password123",
                                                   "date_of_birth": str(young), "display_name": "k"})
    assert r.status_code == 403
    exactly18 = today.replace(year=today.year - 18)
    r = await client.post("/auth/register", json={"email": "ok@x.com", "password": "password123",
                                                   "date_of_birth": str(exactly18), "display_name": "k"})
    assert r.status_code == 200


async def test_auth_required_and_login(client, H):
    assert (await client.get("/me")).status_code == 401
    await H.user("a@x.com")
    assert (await client.post("/auth/login", json={"email": "a@x.com", "password": "wrongpass1"})).status_code == 401
    assert (await client.post("/auth/login", json={"email": "a@x.com", "password": "password123"})).status_code == 200


async def test_sensitive_identity_hidden_until_consent(client, H):
    a, ha = await H.user("a@x.com", gender=("woman", "transgender"), interested=("man",))
    await client.patch("/me/identity", json={"orientations": ["queer"]}, headers=ha)
    b, hb = await H.user("b@x.com", gender=("man",), interested=("woman",))
    card = (await client.get(f"/profiles/{a}", headers=hb)).json()
    assert "orientations" not in card and "gender_identities" not in card
    # Share gender publicly, orientation only with matches.
    await client.patch("/me/identity", json={"visibility": {"gender": "public", "orientation": "matches"}}, headers=ha)
    card = (await client.get(f"/profiles/{a}", headers=hb)).json()
    assert card["gender_identities"] == ["woman", "transgender"]
    assert "orientations" not in card
    # After a match, the 'matches' field becomes visible.
    await client.post("/swipe", json={"target_id": b, "action": "like"}, headers=ha)
    assert (await client.post("/swipe", json={"target_id": a, "action": "like"}, headers=hb)).json()["matched"]
    assert (await client.get(f"/profiles/{a}", headers=hb)).json()["orientations"] == ["queer"]


async def test_feed_respects_mutual_gender_interest(client, H):
    me, hm = await H.user("me@x.com", gender=("woman",), interested=("woman",))
    wl, _ = await H.user("w@x.com", gender=("woman",), interested=("woman", "man"), name="Wendy")
    await H.user("m@x.com", gender=("man",), interested=("woman",), name="Max")   # I don't want men
    await H.user("n@x.com", gender=("woman",), interested=("man",), name="Nina")  # she doesn't want women
    feed = (await client.get("/discover/feed", headers=hm)).json()["items"]
    assert [c["display_name"] for c in feed] == ["Wendy"]


async def test_compatibility_is_explained_not_random(client, H):
    _, hm = await H.user("me@x.com", gender=("man",), interested=("woman",), interests=("travel", "hiking", "jazz"))
    await H.user("a@x.com", name="A", interests=("travel", "hiking"))
    await H.user("b@x.com", name="B", interests=("cooking",), intention="casual_dating")
    first = (await client.get("/discover/feed", headers=hm)).json()["items"]
    again = (await client.get("/discover/feed", headers=hm)).json()["items"]
    assert first == again  # deterministic
    assert first[0]["display_name"] == "A"
    assert any("travel" in r for r in first[0]["compatibility"]["reasons"])
    assert first[1]["compatibility"]["score"] == 0 and first[1]["compatibility"]["reasons"] == []


async def test_match_chat_and_authorization(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com")
    c, hc = await H.user("c@x.com")
    assert not (await client.post("/swipe", json={"target_id": b, "action": "like"}, headers=ha)).json()["matched"]
    assert (await client.post("/swipe", json={"target_id": a, "action": "like"}, headers=hb)).json()["matched"]
    convs = (await client.get("/conversations", headers=ha)).json()
    assert len(convs) == 1
    cid = convs[0]["id"]
    r = await client.post(f"/conversations/{cid}/messages", json={"body": "hi"}, headers=ha)
    assert r.status_code == 200
    assert (await client.get(f"/conversations/{cid}/messages", headers=hb)).json()[0]["body"] == "hi"
    assert (await client.get("/conversations", headers=hb)).json()[0]["unread"] == 1
    await client.post(f"/conversations/{cid}/read", headers=hb)
    assert (await client.get("/conversations", headers=hb)).json()[0]["unread"] == 0
    # Outsider cannot read or write.
    assert (await client.get(f"/conversations/{cid}/messages", headers=hc)).status_code == 404
    assert (await client.post(f"/conversations/{cid}/messages", json={"body": "x"}, headers=hc)).status_code == 404
    # Blocking cuts the chat off.
    await client.post(f"/block/{a}", headers=hb)
    assert (await client.post(f"/conversations/{cid}/messages", json={"body": "x"}, headers=ha)).status_code == 403
    assert (await client.get("/conversations", headers=ha)).json() == []


async def test_free_like_limit_is_enforced_from_plan_config(client, H):
    _, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    ids = [(await H.user(f"u{i}@x.com"))[0] for i in range(3)]
    async with dbmod.session_factory()() as s:
        (await s.get(PlanConfig, "free")).limits = {"likes_per_day": 2, "message_requests_per_day": 5}
        await s.commit()
    codes = [(await client.post("/swipe", json={"target_id": i, "action": "like"}, headers=ha)).status_code for i in ids]
    assert codes == [200, 200, 429]


async def test_nearby_is_opt_in_private_and_k_anonymous(client, H):
    _, h1 = await H.user("v@x.com", gender=("man",), interested=("woman",), loc=LOC)
    # Not opted in -> forbidden.
    assert (await client.get("/nearby/list", headers=h1)).status_code == 403
    await client.put("/me/nearby", json={"enabled": True}, headers=h1)
    # Only the viewer plus one other: below k-anonymity threshold, nothing is revealed.
    await H.user("n1@x.com", loc=(51.508, -0.128), nearby=True)
    r = (await client.get("/nearby/list", headers=h1)).json()
    assert r["items"] == [] and r["withheld_for_privacy"] is True
    await H.user("n2@x.com", loc=(51.509, -0.127), nearby=True)
    await H.user("n3@x.com", loc=(51.510, -0.126), nearby=True)
    r = (await client.get("/nearby/list", headers=h1)).json()
    assert len(r["items"]) == 3 and not r["withheld_for_privacy"]
    for it in r["items"]:
        assert it["distance"].startswith("<") and "lat" not in it and "lng" not in it
    m = (await client.get("/nearby/map", headers=h1)).json()
    pos = {i["id"]: i["marker"] for i in m["items"]}
    # Marker stays inside the coarse cell and never equals the real submitted coordinates.
    assert all(abs(v["lat"] - 51.5) < 0.05 for v in pos.values())
    assert (51.508, -0.128) not in [(v["lat"], v["lng"]) for v in pos.values()]
    # Same marker for a different viewer (cannot be used to triangulate).
    _, h2 = await H.user("v2@x.com", gender=("man",), interested=("woman",), loc=(51.52, -0.14), nearby=True)
    m2 = (await client.get("/nearby/map", headers=h2)).json()
    for i in m2["items"]:
        if i["id"] in pos:
            assert i["marker"] == pos[i["id"]]
    # Turning visibility off removes the user from others' results.
    await client.put("/me/nearby", json={"enabled": False}, headers=h2)
    assert (await client.get("/nearby/list", headers=h2)).status_code == 403


async def test_nearby_advanced_filters_need_plan(client, H):
    _, h = await H.user("v@x.com", gender=("man",), interested=("woman",), loc=LOC, nearby=True)
    assert (await client.get("/nearby/list?verified_only=true", headers=h)).status_code == 402
    await client.post("/billing/dev-grant/plus", headers=h)
    assert (await client.get("/nearby/list?verified_only=true", headers=h)).status_code == 200


async def test_message_request_flow(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com")
    c, hc = await H.user("c@x.com")
    assert (await client.post(f"/message-requests/{b}", json={"message": "hello!"}, headers=ha)).status_code == 200
    assert (await client.post(f"/message-requests/{b}", json={"message": "again"}, headers=ha)).status_code == 409
    inbox = (await client.get("/message-requests", headers=hb)).json()
    assert inbox[0]["message"] == "hello!"
    assert (await client.get("/conversations", headers=ha)).json() == []  # no chat before acceptance
    await client.post(f"/message-requests/{inbox[0]['id']}/accept", headers=hb)
    assert len((await client.get("/conversations", headers=ha)).json()) == 1
    # Decline is final: sender cannot re-request.
    await client.post(f"/message-requests/{c}", json={"message": "yo"}, headers=ha)
    rid = (await client.get("/message-requests", headers=hc)).json()[0]["id"]
    await client.post(f"/message-requests/{rid}/decline", headers=hc)
    assert (await client.post(f"/message-requests/{c}", json={"message": "pls"}, headers=ha)).status_code == 409


async def test_message_request_daily_cap_applies_to_premium_too(client, H):
    _, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    await client.post("/billing/dev-grant/gold", headers=ha)
    ids = [(await H.user(f"u{i}@x.com"))[0] for i in range(6)]
    codes = [(await client.post(f"/message-requests/{i}", json={"message": "hi"}, headers=ha)).status_code for i in ids]
    assert codes == [200] * 5 + [429]


async def test_private_profile_follow_needs_approval(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com", is_private=True)
    assert (await client.post(f"/follow/{b}", headers=ha)).json()["status"] == "pending"
    assert (await client.get("/followers", headers=hb)).json() == []
    await client.post(f"/follow/requests/{a}/approve", headers=hb)
    assert [f["user_id"] for f in (await client.get("/followers", headers=hb)).json()] == [a]
    await client.delete(f"/follow/{b}", headers=ha)
    assert (await client.get("/following", headers=ha)).json() == []


async def test_concierge_gated_and_uses_real_profiles(client, H):
    _, h = await H.user("me@x.com", gender=("man",), interested=("woman",), interests=("travel",))
    assert (await client.post("/concierge/search", json={"query": "someone who loves travel"}, headers=h)).status_code == 402
    await client.post("/billing/dev-grant/plus", headers=h)
    await H.user("t@x.com", name="Trav", dob="1996-01-01", interests=("travel", "cooking"))
    await H.user("o@x.com", name="Old", dob="1970-01-01", interests=("travel",))
    r = (await client.post("/concierge/search", headers=h, json={
        "query": "Find someone aged 25-35 who enjoys traveling and wants a serious relationship"})).json()
    assert r["understood"]["age_min"] == 25 and "travel" in r["understood"]["interests"]
    assert [x["display_name"] for x in r["results"]] == ["Trav"]  # only real, filter-matching people
    assert r["requests_remaining"] == 19


async def test_billing_never_fakes_success(client, H):
    _, h = await H.user("a@x.com")
    r = await client.post("/billing/verify", json={"store": "apple", "product_id": "veo.gold.monthly", "receipt": "x"},
                          headers=h)
    assert r.status_code == 503
    assert (await client.get("/billing/me", headers=h)).json()["tier"] == "free"
    plans = [p["tier"] for p in (await client.get("/billing/plans")).json()]
    assert plans == ["free", "plus", "gold"]  # elite seeded but disabled


async def test_admin_rbac_and_audit(client, H):
    uid, h = await H.user("a@x.com")
    assert (await client.get("/admin/users", headers=h)).status_code == 403
    async with dbmod.session_factory()() as s:
        (await s.get(User, uid)).role = "admin"
        await s.commit()
    assert (await client.put("/admin/plans/elite", json={"enabled": True}, headers=h)).status_code == 200
    assert "elite" in [p["tier"] for p in (await client.get("/billing/plans")).json()]
    assert (await client.get("/admin/audit", headers=h)).json()[0]["action"] == "plan.update"


async def test_report_and_account_deletion_and_export(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com")
    assert (await client.post(f"/report/{b}", json={"reason": "spam"}, headers=ha)).status_code == 200
    exp = (await client.get("/auth/export", headers=hb)).json()
    assert exp["account"]["email"] == "b@x.com"
    assert (await client.delete("/auth/me", headers=hb)).status_code == 200
    assert (await client.get("/me", headers=hb)).status_code == 401
    assert (await client.get(f"/profiles/{b}", headers=ha)).status_code == 404
    assert (await client.get("/discover/feed", headers=ha)).json()["items"] == []
