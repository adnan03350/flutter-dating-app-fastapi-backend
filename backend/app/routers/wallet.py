"""Consumables, boosts, Travel Mode, insights, AI profile optimizer and notification management."""
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..config import get_settings
from ..db import get_db
from ..models import (DeviceToken, IdentityPreference, Like, Location, Match, Notification, PersonalityResponse,
                      Profile, ProfileMedia, User)
from ..models_v2 import WalletBalance
from ..security import current_user
from ..services import entitlements, nearby
from ..services.candidates import Filters, find_candidates

router = APIRouter(tags=["wallet"])
CONSUMABLES = {"boost", "super_spark", "love_note"}

# Store product id -> (wallet key, quantity). Prices live in the stores, not here.
CONSUMABLE_PRODUCTS = {
    "veo.boost.1": ("boost", 1), "veo.boost.5": ("boost", 5),
    "veo.superspark.1": ("super_spark", 1), "veo.superspark.10": ("super_spark", 10),
    "veo.lovenotes.pack": ("love_note", 5),
}


async def balance(db: AsyncSession, uid: int, key: str) -> int:
    row = (await db.execute(select(WalletBalance).where(WalletBalance.user_id == uid, WalletBalance.key == key))).scalar_one_or_none()
    return row.balance if row else 0


async def credit(db: AsyncSession, uid: int, key: str, n: int) -> None:
    row = (await db.execute(select(WalletBalance).where(WalletBalance.user_id == uid, WalletBalance.key == key))).scalar_one_or_none()
    if row is None:
        db.add(WalletBalance(user_id=uid, key=key, balance=n))
    else:
        row.balance += n


async def spend(db: AsyncSession, user: User, key: str) -> None:
    """Atomic decrement (single UPDATE ... WHERE balance > 0) so concurrent requests can't overspend."""
    from sqlalchemy import update
    r = await db.execute(update(WalletBalance).where(
        WalletBalance.user_id == user.id, WalletBalance.key == key, WalletBalance.balance > 0)
        .values(balance=WalletBalance.balance - 1))
    if r.rowcount == 0:
        raise HTTPException(402, f"You have no {key.replace('_', ' ')}s left")


@router.get("/wallet")
async def wallet(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    plan = await entitlements.plan_for(db, user)
    return {k: await balance(db, user.id, k) for k in sorted(CONSUMABLES)} | {
        "products": list(CONSUMABLE_PRODUCTS), "boosts_included_per_month": plan.limits.get("boosts_per_month", 0)}


class ConsumableVerify(BaseModel):
    store: str
    product_id: str
    receipt: str


@router.post("/billing/consumables/verify")
async def verify_consumable(body: ConsumableVerify, user: User = Depends(current_user)):
    if body.product_id not in CONSUMABLE_PRODUCTS:
        raise HTTPException(422, "Unknown product")
    from .billing import NotConfigured, verify_with_store
    try:
        await verify_with_store(body.store, body.product_id, body.receipt)
    except NotConfigured as e:
        raise HTTPException(503, str(e))
    raise HTTPException(501, "Unreachable until store verification is implemented")  # pragma: no cover


@router.post("/billing/dev-grant-wallet/{key}/{n}")
async def dev_grant_wallet(key: str, n: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    if get_settings().app_env not in ("development", "test") or key not in CONSUMABLES or not 0 < n <= 100:
        raise HTTPException(404, "Not found")
    await credit(db, user.id, key, n)
    await db.commit()
    return {key: await balance(db, user.id, key)}


@router.post("/me/boost")
async def boost(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    prof = await db.get(Profile, user.id)
    now = datetime.now(timezone.utc)
    if prof.boosted_until and prof.boosted_until.replace(tzinfo=prof.boosted_until.tzinfo or timezone.utc) > now:
        raise HTTPException(409, "A boost is already active")
    plan = await entitlements.plan_for(db, user)
    source = "plan"
    if plan.limits.get("boosts_per_month", 0) > 0:
        try:
            await entitlements.consume(db, user, "boosts_per_month", "boosts")
        except HTTPException:
            await spend(db, user, "boost")
            source = "wallet"
    else:
        await spend(db, user, "boost")
        source = "wallet"
    prof.boosted_until = now + timedelta(minutes=30)
    await db.commit()
    return {"boosted_until": prof.boosted_until, "source": source}


# ---------------- Travel Mode ----------------
class TravelIn(BaseModel):
    lat: float = Field(ge=-90, le=90)
    lng: float = Field(ge=-180, le=180)


@router.put("/me/travel")
async def set_travel(body: TravelIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    await entitlements.require_feature(db, user, "travel_mode")
    loc = await db.get(Location, user.id)
    if loc is None:
        raise HTTPException(409, "Share an approximate location first")
    loc.travel_x, loc.travel_y = nearby.to_cell(body.lat, body.lng)
    await db.commit()
    return {"travel_mode": True}


@router.delete("/me/travel")
async def clear_travel(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    loc = await db.get(Location, user.id)
    if loc:
        loc.travel_x = loc.travel_y = None
        await db.commit()
    return {"travel_mode": False}


# ---------------- Insights (real aggregates only) ----------------
@router.get("/me/chemistry-insights")
async def insights(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    plan = await entitlements.plan_for(db, user)
    prof = await db.get(Profile, user.id)
    out: dict = {"tier": plan.tier, "level": "basic"}
    if "chemistry_insights" in plan.features:
        pool = await find_candidates(db, user, Filters(), include_swiped=True)
        out["level"] = "enhanced"
        out["pool_size"] = len(pool)
        out["interest_reach"] = {i: sum(1 for c in pool if i in (c.profile.interests or [])) for i in (prof.interests or [])}
        out["intention_breakdown"] = {}
        for c in pool:
            k = c.profile.relationship_intention or "unspecified"
            out["intention_breakdown"][k] = out["intention_breakdown"].get(k, 0) + 1
    if "profile_insights" in plan.features:
        week = datetime.now(timezone.utc) - timedelta(days=7)
        likes7 = await db.scalar(select(func.count()).select_from(Like).where(Like.to_id == user.id, Like.created_at >= week))
        matches7 = await db.scalar(select(func.count()).select_from(Match).where(
            ((Match.user_a == user.id) | (Match.user_b == user.id)), Match.created_at >= week))
        out["level"] = "advanced"
        out["likes_received_7d"] = likes7
        out["matches_7d"] = matches7
    return out


# ---------------- AI profile optimization (rule-based analysis) ----------------
@router.get("/me/profile-optimizer")
async def optimizer(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    await entitlements.require_feature(db, user, "ai_profile_optimization")
    prof = await db.get(Profile, user.id)
    media = len((await db.execute(select(ProfileMedia.id).where(ProfileMedia.user_id == user.id))).all())
    answers = len((await db.execute(select(PersonalityResponse.id).where(PersonalityResponse.user_id == user.id))).all())
    ident = await db.get(IdentityPreference, user.id)
    tips = []

    def tip(area, text, impact):
        tips.append({"area": area, "suggestion": text, "impact": impact})
    if media < 3:
        tip("photos", f"You have {media} photo(s). Profiles with 3+ show more of your personality.", "high")
    if len(prof.bio or "") < 80:
        tip("bio", "Your bio is short. A few sentences about what you enjoy and want gives people something to start with.", "high")
    if len(prof.prompts or []) < 2:
        tip("prompts", "Add 2-3 prompts; they are the easiest conversation starters.", "medium")
    if len(prof.interests or []) < 5:
        tip("interests", "Add more interests so we can explain why you click with people.", "medium")
    if not (prof.personality or {}).get("values"):
        tip("values", "Choose your values - they feed your Chemistry Passport.", "low")
    if answers < 3:
        tip("personality", "Answer more personality questions to enrich your Chemistry Passport.", "low")
    if not prof.verified:
        tip("verification", "Verify with a selfie to earn a verified badge.", "medium")
    if ident and not ident.interested_in:
        tip("preferences", "Set who you'd like to meet.", "high")
    return {"method": "rule-based analysis of your profile completeness", "tips": tips, "score_inputs": {
        "photos": media, "bio_chars": len(prof.bio or ""), "prompts": len(prof.prompts or []),
        "interests": len(prof.interests or []), "personality_answers": answers}}


# ---------------- Notifications management ----------------
@router.post("/notifications/read-all")
async def read_all(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    for n in (await db.execute(select(Notification).where(Notification.user_id == user.id, Notification.read.is_(False)))).scalars():
        n.read = True
    await db.commit()
    return {"ok": True}


@router.post("/notifications/{nid}/read")
async def read_one(nid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    n = await db.get(Notification, nid)
    if not n or n.user_id != user.id:
        raise HTTPException(404, "Not found")
    n.read = True
    await db.commit()
    return {"ok": True}


@router.delete("/notifications/{nid}")
async def delete_notification(nid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    n = await db.get(Notification, nid)
    if not n or n.user_id != user.id:
        raise HTTPException(404, "Not found")
    await db.delete(n)
    await db.commit()
    return {"ok": True}


PREF_KEYS = {"messages", "matches", "likes", "follows", "message_requests", "mystery", "marketing"}


@router.get("/me/notification-prefs")
async def get_prefs(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    prof = await db.get(Profile, user.id)
    return {k: (prof.notification_prefs or {}).get(k, k != "marketing") for k in sorted(PREF_KEYS)}


@router.put("/me/notification-prefs")
async def set_prefs(body: dict[str, bool], user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    if set(body) - PREF_KEYS:
        raise HTTPException(422, f"Unknown keys: {sorted(set(body) - PREF_KEYS)}")
    prof = await db.get(Profile, user.id)
    prof.notification_prefs = {**(prof.notification_prefs or {}), **body}
    await db.commit()
    return await get_prefs(user, db)


class DeviceIn(BaseModel):
    token: str = Field(min_length=10, max_length=300)
    platform: str


@router.post("/devices")
async def register_device(body: DeviceIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    if body.platform not in ("ios", "android"):
        raise HTTPException(422, "platform must be ios or android")
    row = (await db.execute(select(DeviceToken).where(DeviceToken.token == body.token))).scalar_one_or_none()
    if row:
        row.user_id = user.id
    else:
        db.add(DeviceToken(user_id=user.id, token=body.token, platform=body.platform))
    await db.commit()
    return {"ok": True}
