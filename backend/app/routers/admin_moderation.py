from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import FeatureFlag, Message, Notification, Profile, ProfileMedia, Purchase, Report, User
from ..models_v2 import Moment, Story, VerificationRecord
from ..security import require_role
from ..services import storage
from .admin import audit
from .media import review_verification

router = APIRouter(prefix="/admin", tags=["admin"])
staff = require_role("moderator", "admin")
admin_only = require_role("admin")


@router.get("/verifications")
async def pending_verifications(_: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(VerificationRecord, Profile).join(Profile, Profile.user_id == VerificationRecord.user_id)
                             .where(VerificationRecord.status == "pending").order_by(VerificationRecord.id))).all()
    # Selfie URLs are short-lived (2 min) and only issued to staff.
    return [{"id": v.id, "user_id": v.user_id, "display_name": p.display_name,
             "selfie_url": storage.sign(v.selfie_key, ttl=120, staff=True), "submitted_at": v.created_at} for v, p in rows]


class ReviewIn(BaseModel):
    approve: bool
    note: str = ""


@router.post("/verifications/{vid}/review")
async def review(vid: int, body: ReviewIn, actor: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    rec = await review_verification(db, actor, vid, body.approve, body.note)
    await audit(db, actor, "verification.review", f"user:{rec.user_id}", approved=body.approve)
    await db.commit()
    return {"status": rec.status}


@router.get("/media/pending")
async def pending_media(_: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(ProfileMedia).where(ProfileMedia.moderation_status == "pending").order_by(ProfileMedia.id).limit(100))).scalars()
    return [{"id": m.id, "user_id": m.user_id, "kind": m.kind, "url": storage.sign(m.storage_key, ttl=300)} for m in rows]


@router.post("/media/{mid}/{decision}")
async def moderate_media(mid: int, decision: str, actor: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    m = await db.get(ProfileMedia, mid)
    if not m or decision not in ("approve", "reject"):
        raise HTTPException(404, "Not found")
    m.moderation_status = "approved" if decision == "approve" else "rejected"
    await audit(db, actor, f"media.{decision}", f"media:{mid}")
    await db.commit()
    return {"status": m.moderation_status}


@router.delete("/moments/{mid}")
async def remove_moment(mid: int, actor: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    m = await db.get(Moment, mid)
    if not m:
        raise HTTPException(404, "Not found")
    m.status = "removed"
    await audit(db, actor, "moment.remove", f"moment:{mid}")
    await db.commit()
    return {"ok": True}


@router.delete("/stories/{sid}")
async def remove_story(sid: int, actor: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    s = await db.get(Story, sid)
    if not s:
        raise HTTPException(404, "Not found")
    await db.delete(s)
    await audit(db, actor, "story.remove", f"story:{sid}")
    await db.commit()
    return {"ok": True}


@router.get("/flags")
async def flags(_: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    return {f.key: f.enabled for f in (await db.execute(select(FeatureFlag))).scalars()}


@router.get("/overview")
async def overview(_: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    """Operational counts straight from the database. No revenue figures: store payouts are reported by
    App Store Connect / Play Console; this only counts verified purchase records."""
    count = lambda stmt: db.scalar(stmt)  # noqa: E731
    return {
        "users": await count(select(func.count()).select_from(User).where(User.status != "deleted")),
        "suspended": await count(select(func.count()).select_from(User).where(User.status == "suspended")),
        "by_tier": {t: n for t, n in (await db.execute(select(User.tier, func.count()).group_by(User.tier))).all()},
        "open_reports": await count(select(func.count()).select_from(Report).where(Report.status == "open")),
        "pending_verifications": await count(select(func.count()).select_from(VerificationRecord).where(VerificationRecord.status == "pending")),
        "pending_media": await count(select(func.count()).select_from(ProfileMedia).where(ProfileMedia.moderation_status == "pending")),
        "verified_purchases": await count(select(func.count()).select_from(Purchase)),
        "messages_total": await count(select(func.count()).select_from(Message)),
        "notifications_unread": await count(select(func.count()).select_from(Notification).where(Notification.read.is_(False))),
    }
