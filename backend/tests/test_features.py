from datetime import date

import pytest

from app import db as dbmod
from app.models import User
from app.security import age_from_dob

pytestmark = pytest.mark.asyncio

PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
LOC = (51.5074, -0.1278)


async def make_admin(client, H, email="root@x.com"):
    uid, h = await H.user(email)
    async with dbmod.session_factory()() as s:
        (await s.get(User, uid)).role = "admin"
        await s.commit()
    return uid, h


async def upload(client, h, purpose="profile", data=PNG, name="a.png"):
    return await client.post("/media/upload", headers=h, data={"purpose": purpose}, files={"file": (name, data, "image/png")})


async def test_media_upload_validation_signing_and_moderation(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com")
    _, hadmin = await make_admin(client, H)
    # Content is sniffed: a text file renamed .png is rejected.
    assert (await upload(client, hb, data=b"not an image at all")).status_code == 415
    r = await upload(client, hb)
    assert r.status_code == 200, r.text
    mid, url = r.json()["id"], r.json()["url"]
    assert r.json()["moderation_status"] == "pending"
    assert (await client.get(url)).content == PNG  # signed URL works
    bad = url.replace("sig=", "sig=00")
    assert (await client.get(bad)).status_code == 403
    # Pending media is invisible to others until approved.
    assert (await client.get(f"/profiles/{b}", headers=ha)).json()["media"] == []
    assert (await client.post(f"/admin/media/{mid}/approve", headers=hadmin)).status_code == 200
    assert len((await client.get(f"/profiles/{b}", headers=ha)).json()["media"]) == 1
    # Non-staff cannot moderate.
    assert (await client.post(f"/admin/media/{mid}/reject", headers=ha)).status_code == 403
    # Reorder + delete (owner only).
    r2 = await upload(client, hb)
    ids = [mid, r2.json()["id"]]
    assert (await client.put("/me/media/order", json={"ids": ids[::-1]}, headers=hb)).status_code == 200
    assert (await client.put("/me/media/order", json={"ids": ids[:1]}, headers=hb)).status_code == 422
    assert (await client.delete(f"/me/media/{mid}", headers=ha)).status_code == 404
    assert (await client.delete(f"/me/media/{mid}", headers=hb)).status_code == 200


async def test_storage_blocks_path_traversal():
    from fastapi import HTTPException

    from app.services import storage
    with pytest.raises(HTTPException):
        storage.save_local("../../evil.png", b"x")


async def test_selfie_verification_is_private_and_staff_reviewed(client, H):
    uid, h = await H.user("a@x.com")
    _, hadmin = await make_admin(client, H)
    assert (await client.post("/me/verification", headers=h, files={"file": ("s.txt", b"hello", "text/plain")})).status_code == 415
    assert (await client.post("/me/verification", headers=h, files={"file": ("s.png", PNG, "image/png")})).json()["status"] == "pending"
    assert (await client.post("/me/verification", headers=h, files={"file": ("s.png", PNG, "image/png")})).status_code == 409
    st = (await client.get("/me/verification", headers=h)).json()
    assert st == {"verified": False, "status": "pending", "note": ""}
    assert (await client.get("/admin/verifications", headers=h)).status_code == 403
    q = (await client.get("/admin/verifications", headers=hadmin)).json()
    assert len(q) == 1 and q[0]["selfie_url"]
    # Staff link works, but the same private key can never be fetched through the public signer.
    assert (await client.get(q[0]["selfie_url"])).status_code == 403  # /media/file refuses private keys
    await client.post(f"/admin/verifications/{q[0]['id']}/review", json={"approve": True}, headers=hadmin)
    assert (await client.get("/me/verification", headers=h)).json()["verified"] is True
    me = (await client.get("/me", headers=h)).json()
    assert "verification" not in str(me["media"])


async def test_mystery_connection_anonymity_and_consented_reveal(client, H):
    a, ha = await H.user("a@x.com", name="Alice", gender=("man",), interested=("woman",), interests=("travel", "jazz"))
    b, hb = await H.user("b@x.com", name="Beatrice", interests=("travel", "cooking"))
    assert (await client.post("/mystery/start", headers=ha)).status_code == 402  # Plus feature
    await client.post("/billing/dev-grant/plus", headers=ha)
    s = (await client.post("/mystery/start", headers=ha)).json()
    blob = str(s)
    assert "Beatrice" not in blob and "media" not in blob and s["clues"]["decade"] == f"{age_from_dob(date(1995, 1, 1)) // 10 * 10}s"
    assert "travel" in s["clues"]["interests"]
    # Recipient can't see the session until the initiator has expressed interest.
    assert (await client.get("/mystery", headers=hb)).json() == []
    await client.post(f"/mystery/{s['id']}/interest", headers=ha)
    inbox = (await client.get("/mystery", headers=hb)).json()
    assert len(inbox) == 1 and "Alice" not in str(inbox)
    # Reveal is refused before mutual interest.
    assert (await client.post(f"/mystery/{s['id']}/reveal", headers=ha)).status_code == 409
    m = (await client.post(f"/mystery/{s['id']}/interest", headers=hb)).json()
    assert m["status"] == "matched" and m["conversation_id"]
    # Chat exists but identities stay hidden.
    convs = (await client.get("/conversations", headers=ha)).json()
    assert convs[0]["display_name"] == f"Mystery #{s['id']}" and convs[0]["user_id"] is None
    # One-sided consent does not reveal.
    r = (await client.post(f"/mystery/{s['id']}/reveal", headers=ha)).json()
    assert r["status"] == "matched" and "revealed" not in r
    assert (await client.get("/conversations", headers=ha)).json()[0]["user_id"] is None
    r = (await client.post(f"/mystery/{s['id']}/reveal", headers=hb)).json()
    assert r["status"] == "revealed" and r["revealed"]["display_name"] == "Alice"
    assert (await client.get("/conversations", headers=ha)).json()[0]["display_name"] == "Beatrice"


async def test_mystery_block_closes_access(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com")
    await client.post("/billing/dev-grant/plus", headers=ha)
    s = (await client.post("/mystery/start", headers=ha)).json()
    await client.post(f"/mystery/{s['id']}/interest", headers=ha)
    await client.post(f"/block/{a}", headers=hb)
    assert (await client.get("/mystery", headers=hb)).json() == []
    assert (await client.post(f"/mystery/{s['id']}/interest", headers=hb)).status_code == 404


async def _matched_pair(client, H):
    a, ha = await H.user("a@x.com", name="Alice", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com", name="Bea")
    await client.post("/swipe", json={"target_id": b, "action": "like"}, headers=ha)
    await client.post("/swipe", json={"target_id": a, "action": "like"}, headers=hb)
    cid = (await client.get("/conversations", headers=ha)).json()[0]["id"]
    return a, ha, b, hb, cid


async def test_this_or_that_reveals_only_after_both_answer(client, H):
    a, ha, b, hb, cid = await _matched_pair(client, H)
    e = (await client.post(f"/conversations/{cid}/experiences", json={"kind": "this_or_that"}, headers=ha)).json()
    qs = len(e["state"]["questions"])
    mine = {str(i): 0 for i in range(qs)}
    r = (await client.post(f"/experiences/{e['id']}/respond", json={"answers": mine}, headers=ha)).json()
    assert "their_answers" not in r["state"]
    r = (await client.post(f"/experiences/{e['id']}/respond", json={"answers": {str(i): i % 2 for i in range(qs)}}, headers=hb)).json()
    assert r["status"] == "done" and r["state"]["same_count"] == len([i for i in range(qs) if i % 2 == 0])


async def test_two_truths_hides_the_lie_from_guesser(client, H):
    a, ha, b, hb, cid = await _matched_pair(client, H)
    e = (await client.post(f"/conversations/{cid}/experiences", headers=ha, json={
        "kind": "two_truths", "statements": ["I've climbed Kilimanjaro", "I speak 3 languages", "I own a boat"], "lie_index": 2})).json()
    seen = (await client.get(f"/conversations/{cid}/experiences", headers=hb)).json()[0]
    assert "lie_index" not in seen["state"]
    assert (await client.post(f"/experiences/{e['id']}/respond", json={"guess": 1}, headers=ha)).status_code == 409  # author can't guess
    r = (await client.post(f"/experiences/{e['id']}/respond", json={"guess": 2}, headers=hb)).json()
    assert r["state"]["correct"] is True and r["state"]["lie_index"] == 2


async def test_date_plans_and_outsider_access(client, H):
    a, ha, b, hb, cid = await _matched_pair(client, H)
    _, hc = await H.user("c@x.com")
    r = await client.post(f"/conversations/{cid}/date-plans", headers=ha, json={"title": "Coffee", "when_at": "2020-01-01T10:00:00Z"})
    assert r.status_code == 422  # past
    pid = (await client.post(f"/conversations/{cid}/date-plans", headers=ha, json={"title": "Coffee", "place": "Cafe", "when_at": "2099-01-01T10:00:00Z"})).json()["id"]
    assert (await client.post(f"/date-plans/{pid}/accept", headers=ha)).status_code == 409  # proposer can't self-accept
    assert (await client.post(f"/date-plans/{pid}/accept", headers=hb)).json()["status"] == "accepted"
    assert (await client.get(f"/conversations/{cid}/date-plans", headers=hc)).status_code == 404
    assert (await client.post(f"/conversations/{cid}/experiences", json={"kind": "bucket_list"}, headers=hc)).status_code == 404


async def test_stories_visibility(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com")
    c, hc = await H.user("c@x.com")
    key = (await upload(client, ha, "story")).json()["key"]
    sid = (await client.post("/stories", headers=ha, json={"media_key": key, "kind": "photo", "visibility": "followers"})).json()["id"]
    assert (await client.get("/stories", headers=hb)).json() == []  # not following
    await client.post(f"/follow/{a}", headers=hb)
    feed = (await client.get("/stories", headers=hb)).json()
    assert feed[0]["stories"][0]["id"] == sid and feed[0]["stories"][0]["url"]
    assert (await client.get("/stories", headers=hc)).json() == []
    assert (await client.post(f"/stories/{sid}/react", json={"emoji": "🔥"}, headers=hc)).status_code == 404
    assert (await client.post(f"/stories/{sid}/react", json={"emoji": "🔥"}, headers=hb)).status_code == 200
    # Cannot publish someone else's media.
    other_key = (await upload(client, hb, "story")).json()["key"]
    assert (await client.post("/stories", headers=ha, json={"media_key": other_key, "kind": "photo"})).status_code == 422
    await client.post(f"/block/{b}", headers=ha)
    assert (await client.get("/stories", headers=hb)).json() == []


async def test_moments_feed_privacy_likes_comments(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",), is_private=True)
    b, hb = await H.user("b@x.com")
    key = (await upload(client, ha, "moment")).json()["key"]
    mid = (await client.post("/moments", headers=ha, json={"media_key": key, "kind": "photo", "caption": "hi"})).json()["id"]
    assert (await client.get("/moments", headers=hb)).json() == []  # private profile
    assert (await client.post(f"/moments/{mid}/like", headers=hb)).status_code == 404
    await client.post(f"/follow/{a}", headers=hb)
    await client.post(f"/follow/requests/{b}/approve", headers=ha)
    feed = (await client.get("/moments", headers=hb)).json()
    assert [m["id"] for m in feed] == [mid]
    assert (await client.post(f"/moments/{mid}/like", headers=hb)).json()["liked"] is True
    await client.post(f"/moments/{mid}/comments", json={"body": "nice"}, headers=hb)
    feed = (await client.get("/moments", headers=hb)).json()
    assert feed[0]["likes"] == 1 and feed[0]["comments"] == 1 and feed[0]["liked_by_me"]
    # Staff removal hides it.
    _, hadmin = await make_admin(client, H)
    await client.delete(f"/admin/moments/{mid}", headers=hadmin)
    assert (await client.get("/moments", headers=hb)).json() == []


async def test_boost_wallet_and_super_spark(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com")
    assert (await client.post("/me/boost", headers=ha)).status_code == 402  # free plan, empty wallet
    await client.post("/billing/dev-grant-wallet/boost/1", headers=ha)
    assert (await client.post("/me/boost", headers=ha)).json()["source"] == "wallet"
    assert (await client.get("/wallet", headers=ha)).json()["boost"] == 0
    assert (await client.post("/me/boost", headers=ha)).status_code == 409  # already active
    assert (await client.post("/swipe", json={"target_id": b, "action": "like", "super_spark": True}, headers=ha)).status_code == 402
    await client.post("/billing/dev-grant-wallet/super_spark/1", headers=ha)
    assert (await client.post("/swipe", json={"target_id": b, "action": "like", "super_spark": True}, headers=ha)).status_code == 200
    assert (await client.get("/wallet", headers=ha)).json()["super_spark"] == 0
    r = await client.post("/billing/consumables/verify", json={"store": "apple", "product_id": "veo.boost.5", "receipt": "x"}, headers=ha)
    assert r.status_code == 503  # no fake purchases


async def test_boosted_profiles_rank_first(client, H):
    _, hm = await H.user("me@x.com", gender=("man",), interested=("woman",), interests=("travel", "hiking"))
    await H.user("good@x.com", name="Good", interests=("travel", "hiking"))
    _, hb = await H.user("boosted@x.com", name="Boosted", interests=("cooking",))
    await client.post("/billing/dev-grant-wallet/boost/1", headers=hb)
    await client.post("/me/boost", headers=hb)
    names = [c["display_name"] for c in (await client.get("/discover/feed", headers=hm)).json()["items"]]
    assert names == ["Boosted", "Good"]


async def test_travel_mode_moves_discoverability(client, H):
    _, hv = await H.user("v@x.com", gender=("man",), interested=("woman",), loc=LOC, nearby=True)
    for i in range(3):
        await H.user(f"p{i}@x.com", loc=(48.8566 + i * 0.001, 2.3522), nearby=True)  # Paris
    assert (await client.get("/nearby/list", headers=hv)).json()["withheld_for_privacy"] is True  # Paris is >50 km away
    assert (await client.put("/me/travel", json={"lat": 48.8566, "lng": 2.3522}, headers=hv)).status_code == 402
    await client.post("/billing/dev-grant/plus", headers=hv)
    assert (await client.put("/me/travel", json={"lat": 48.8566, "lng": 2.3522}, headers=hv)).status_code == 200
    items = (await client.get("/nearby/list", headers=hv)).json()["items"]
    assert len(items) == 3 and all(i["distance"].startswith("<") for i in items)
    await client.delete("/me/travel", headers=hv)
    assert (await client.get("/nearby/list", headers=hv)).json()["withheld_for_privacy"] is True


async def test_notification_prefs_suppress_and_manage(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    b, hb = await H.user("b@x.com")
    await client.put("/me/notification-prefs", json={"follows": False}, headers=hb)
    await client.post(f"/follow/{b}", headers=ha)
    assert [n for n in (await client.get("/notifications", headers=hb)).json() if n["kind"] == "follow"] == []
    await client.put("/me/notification-prefs", json={"follows": True}, headers=hb)
    await client.delete(f"/follow/{b}", headers=ha)
    await client.post(f"/follow/{b}", headers=ha)
    ns = (await client.get("/notifications", headers=hb)).json()
    assert len(ns) == 1
    await client.post(f"/notifications/{ns[0]['id']}/read", headers=hb)
    assert (await client.get("/notifications", headers=hb)).json()[0]["read"] is True
    assert (await client.post(f"/notifications/{ns[0]['id']}/read", headers=ha)).status_code == 404
    assert (await client.put("/me/notification-prefs", json={"bogus": True}, headers=hb)).status_code == 422


async def test_optimizer_and_insights_are_gated_and_grounded(client, H):
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",), interests=("travel",))
    await H.user("b@x.com", interests=("travel", "yoga"))
    assert (await client.get("/me/profile-optimizer", headers=ha)).status_code == 402
    assert (await client.get("/me/chemistry-insights", headers=ha)).json()["level"] == "basic"
    await client.post("/billing/dev-grant/gold", headers=ha)
    tips = (await client.get("/me/profile-optimizer", headers=ha)).json()
    assert {t["area"] for t in tips["tips"]} >= {"photos", "bio", "verification"}
    ins = (await client.get("/me/chemistry-insights", headers=ha)).json()
    assert ins["level"] == "advanced" and ins["interest_reach"] == {"travel": 1} and ins["likes_received_7d"] == 0


async def test_elite_is_controlled_by_remote_flag(client, H):
    _, hadmin = await make_admin(client, H)
    assert "elite" not in [p["tier"] for p in (await client.get("/billing/plans")).json()]
    await client.put("/admin/flags/plan_elite", json={"enabled": True}, headers=hadmin)
    async with dbmod.session_factory()() as s:  # flag alone is not enough: plan row must also be enabled
        from app.models import PlanConfig
        (await s.get(PlanConfig, "elite")).enabled = True
        await s.commit()
    assert "elite" in [p["tier"] for p in (await client.get("/billing/plans")).json()]
    await client.put("/admin/flags/plan_elite", json={"enabled": False}, headers=hadmin)
    assert "elite" not in [p["tier"] for p in (await client.get("/billing/plans")).json()]


async def test_admin_overview_counts_real_rows(client, H):
    _, hadmin = await make_admin(client, H)
    await H.user("a@x.com")
    o = (await client.get("/admin/overview", headers=hadmin)).json()
    assert o["users"] == 2 and o["verified_purchases"] == 0 and o["by_tier"] == {"free": 2}


async def test_deleting_account_removes_content_and_files(client, H):
    from app.config import get_settings
    a, ha = await H.user("a@x.com", gender=("man",), interested=("woman",))
    r = await upload(client, ha, "profile")
    key = r.json()["key"]
    skey = (await upload(client, ha, "story")).json()["key"]
    await client.post("/stories", headers=ha, json={"media_key": skey, "kind": "photo"})
    import os
    assert os.path.exists(os.path.join(get_settings().media_dir, key))
    await client.delete("/auth/me", headers=ha)
    assert not os.path.exists(os.path.join(get_settings().media_dir, key))
    assert not os.path.exists(os.path.join(get_settings().media_dir, skey))


@pytest.mark.skipif(__import__("os").environ.get("TEST_DB") != "postgres" and not __import__("os").environ.get("TEST_DATABASE_URL"),
                    reason="needs PostgreSQL + pgvector")
async def test_pgvector_orders_candidates_by_similarity(client, H):
    from app.services import embeddings
    me, hm = await H.user("me@x.com", gender=("man",), interested=("woman",), interests=("travel", "hiking", "jazz"))
    near, _ = await H.user("near@x.com", name="near", interests=("travel", "hiking", "jazz"))
    far, _ = await H.user("far@x.com", name="far", interests=("gaming", "anime", "cooking"), intention="casual_dating")
    async with dbmod.session_factory()() as s:
        ids = await embeddings.nearest_ids(s, me)
    assert ids.index(near) < ids.index(far)
