from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import AuditLog, FeatureFlag, PlanConfig, Profile, Report, User
from ..security import require_role

router = APIRouter(prefix="/admin", tags=["admin"])
staff = require_role("moderator", "admin")
admin_only = require_role("admin")


async def audit(db: AsyncSession, actor: User, action: str, target: str = "", **meta):
    db.add(AuditLog(actor_id=actor.id, action=action, target=target, meta=meta))


@router.get("/stats")
async def stats(_: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    """Real counts only."""
    count = lambda col: db.scalar(select(func.count()).select_from(col))  # noqa: E731
    return {
        "users": await count(User), "reports_open": await db.scalar(
            select(func.count()).select_from(Report).where(Report.status == "open")),
        "paying_users": await db.scalar(select(func.count()).select_from(User).where(User.tier != "free")),
    }


@router.get("/users")
async def users(q: str = "", limit: int = 50, offset: int = 0, _: User = Depends(staff),
                db: AsyncSession = Depends(get_db)):
    stmt = select(User, Profile).join(Profile, Profile.user_id == User.id, isouter=True)
    if q:
        stmt = stmt.where(User.email.ilike(f"%{q}%") | Profile.display_name.ilike(f"%{q}%"))
    rows = (await db.execute(stmt.order_by(User.id).limit(min(limit, 200)).offset(offset))).all()
    return [{"id": u.id, "email": u.email, "status": u.status, "tier": u.tier, "role": u.role,
             "display_name": p.display_name if p else None} for u, p in rows]


class StatusIn(BaseModel):
    status: str


@router.post("/users/{user_id}/status")
async def set_status(user_id: int, body: StatusIn, actor: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    if body.status not in ("active", "suspended"):
        raise HTTPException(422, "status must be active or suspended")
    u = await db.get(User, user_id)
    if not u or u.role == "admin":
        raise HTTPException(404, "User not found")
    u.status = body.status
    await audit(db, actor, "user.status", f"user:{user_id}", status=body.status)
    await db.commit()
    return {"ok": True}


@router.post("/users/{user_id}/verify")
async def verify_user(user_id: int, actor: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    """Verified badges are granted only by staff after a real verification check."""
    p = await db.get(Profile, user_id)
    if not p:
        raise HTTPException(404, "User not found")
    p.verified = True
    await audit(db, actor, "user.verify", f"user:{user_id}")
    await db.commit()
    return {"ok": True}


@router.get("/reports")
async def reports(status: str = "open", _: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(Report).where(Report.status == status).order_by(Report.id.desc()).limit(200))).scalars()
    return [{"id": r.id, "reporter_id": r.reporter_id, "target_user_id": r.target_user_id, "reason": r.reason,
             "details": r.details, "created_at": r.created_at} for r in rows]


@router.post("/reports/{report_id}/{decision}")
async def resolve_report(report_id: int, decision: str, actor: User = Depends(staff), db: AsyncSession = Depends(get_db)):
    r = await db.get(Report, report_id)
    if not r or decision not in ("actioned", "dismissed"):
        raise HTTPException(404, "Report not found or bad decision")
    r.status = decision
    await audit(db, actor, "report.resolve", f"report:{report_id}", decision=decision)
    await db.commit()
    return {"ok": True}


class FlagIn(BaseModel):
    enabled: bool


@router.put("/flags/{key}")
async def set_flag(key: str, body: FlagIn, actor: User = Depends(admin_only), db: AsyncSession = Depends(get_db)):
    f = await db.get(FeatureFlag, key) or FeatureFlag(key=key)
    f.enabled = body.enabled
    db.add(f)
    await audit(db, actor, "flag.set", key, enabled=body.enabled)
    await db.commit()
    return {"key": key, "enabled": f.enabled}


class PlanIn(BaseModel):
    enabled: bool | None = None
    limits: dict | None = None


@router.put("/plans/{tier}")
async def update_plan(tier: str, body: PlanIn, actor: User = Depends(admin_only), db: AsyncSession = Depends(get_db)):
    p = await db.get(PlanConfig, tier)
    if not p:
        raise HTTPException(404, "Plan not found")
    if body.enabled is not None:
        p.enabled = body.enabled
        if tier == "elite":  # Elite availability is governed by the remote feature flag
            f = await db.get(FeatureFlag, "plan_elite") or FeatureFlag(key="plan_elite")
            f.enabled = body.enabled
            db.add(f)
    if body.limits is not None:
        p.limits = {**p.limits, **body.limits}
    await audit(db, actor, "plan.update", tier, **body.model_dump(exclude_none=True))
    await db.commit()
    return {"tier": tier, "enabled": p.enabled, "limits": p.limits}


@router.get("/audit")
async def audit_log(_: User = Depends(admin_only), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(AuditLog).order_by(AuditLog.id.desc()).limit(200))).scalars()
    return [{"id": a.id, "actor_id": a.actor_id, "action": a.action, "target": a.target, "meta": a.meta,
             "at": a.created_at} for a in rows]
