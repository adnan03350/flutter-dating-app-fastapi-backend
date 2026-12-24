from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel
from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import Conversation, IdentityPreference, Like, Match, Pass, Profile, User
from ..security import blocked_between, current_user
from ..services import entitlements, matching
from ..services.candidates import Candidate, Filters, find_candidates, is_match, serialize
from ..services.notify import notify

router = APIRouter(tags=["discovery"])


def _filters(age_min, age_max, intentions, interests, verified_only) -> Filters:
    return Filters(age_min=age_min, age_max=age_max, intentions=intentions or [], interests=interests or [],
                   verified_only=verified_only)


async def _ranked(db, me, cands: list[Candidate]):
    my_prof = await db.get(Profile, me.id)
    rows = []
    for c in cands:
        comp = matching.compute(my_prof, c.profile)
        card = await serialize(db, me, c)
        card["compatibility"] = {"score": comp.score, "reasons": comp.reasons, "signals": comp.signals}
        rows.append((card["boosted"], comp.score, c.user.last_active_at, card))
    rows.sort(key=lambda r: (r[0], r[1], r[2]), reverse=True)
    return [r[3] for r in rows]


@router.get("/discover/feed")
async def feed(age_min: int | None = Query(None, ge=18), age_max: int | None = Query(None, le=99),
               intentions: list[str] | None = Query(None), interests: list[str] | None = Query(None),
               verified_only: bool = False, limit: int = Query(20, le=50), offset: int = 0,
               user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    cands = await find_candidates(db, user, _filters(age_min, age_max, intentions, interests, verified_only))
    ranked = await _ranked(db, user, cands)
    return {"items": ranked[offset:offset + limit], "total": len(ranked)}


@router.get("/discover/orbit")
async def orbit(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    """Candidates grouped by the interest they share most with the caller (transparent grouping)."""
    me = await db.get(Profile, user.id)
    mine = set(me.interests or [])
    ranked = await _ranked(db, user, await find_candidates(db, user, Filters()))
    groups: dict[str, list] = {}
    for card in ranked[:30]:
        shared = sorted(mine & set(card["interests"]))
        groups.setdefault(shared[0] if shared else "other", []).append(card)
    return {"groups": [{"label": k, "profiles": v} for k, v in groups.items()]}


class SwipeIn(BaseModel):
    target_id: int
    action: str  # like | pass
    priority: bool = False
    super_spark: bool = False


async def _make_match(db: AsyncSession, a: int, b: int) -> None:
    lo, hi = sorted((a, b))
    db.add(Match(user_a=lo, user_b=hi))
    exists = (await db.execute(select(Conversation.id).where(
        Conversation.user_a == lo, Conversation.user_b == hi))).first()
    if not exists:
        db.add(Conversation(user_a=lo, user_b=hi, origin="match"))
    await notify(db, a, "match", with_user=b)
    await notify(db, b, "match", with_user=a)


@router.post("/swipe")
async def swipe(body: SwipeIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    if body.target_id == user.id:
        raise HTTPException(422, "Cannot swipe on yourself")
    target = await db.get(User, body.target_id)
    if not target or target.status != "active" or await blocked_between(db, user.id, target.id):
        raise HTTPException(404, "User not found")
    if body.action == "pass":
        if not (await db.execute(select(Pass.id).where(Pass.from_id == user.id, Pass.to_id == target.id))).first():
            db.add(Pass(from_id=user.id, to_id=target.id))
        await db.commit()
        return {"matched": False}
    if body.action != "like":
        raise HTTPException(422, "action must be like or pass")
    if (await db.execute(select(Like.id).where(Like.from_id == user.id, Like.to_id == target.id))).first():
        return {"matched": await is_match(db, user.id, target.id)}
    remaining = -1
    if body.super_spark:  # purchased consumable: stands out to the recipient, doesn't use the daily like quota
        from .wallet import spend
        await spend(db, user, "super_spark")
    else:
        if body.priority:
            await entitlements.require_feature(db, user, "priority_likes")
        remaining = await entitlements.consume(db, user, "likes_per_day", "likes")
    db.add(Like(from_id=user.id, to_id=target.id, priority=body.priority or body.super_spark))
    reverse = (await db.execute(select(Like.id).where(Like.from_id == target.id, Like.to_id == user.id))).first()
    matched = reverse is not None
    if matched:
        await _make_match(db, user.id, target.id)
    else:
        await notify(db, target.id, "like", anonymous=True)  # identity gated behind 'see_likes'
    await db.commit()
    return {"matched": matched, "likes_remaining": remaining}


@router.get("/likes/received")
async def likes_received(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    plan = await entitlements.plan_for(db, user)
    liker_ids = list((await db.execute(select(Like.from_id).where(Like.to_id == user.id))).scalars())
    if "see_likes" not in plan.features:
        return {"count": len(liker_ids), "locked": True, "items": []}
    cands = [c for c in await find_candidates(db, user, Filters(), include_swiped=True) if c.user.id in liker_ids]
    return {"count": len(liker_ids), "locked": False, "items": [await serialize(db, user, c) for c in cands]}


@router.get("/matches")
async def matches(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(Match).where(or_(Match.user_a == user.id, Match.user_b == user.id))
                             .order_by(Match.created_at.desc()))).scalars().all()
    out = []
    for m in rows:
        other = m.user_b if m.user_a == user.id else m.user_a
        p = await db.get(Profile, other)
        if p and (u := await db.get(User, other)) and u.status == "active" and not await blocked_between(db, user.id, other):
            out.append({"user_id": other, "display_name": p.display_name, "matched_at": m.created_at})
    return out


@router.get("/profiles/{user_id}")
async def profile_detail(user_id: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    target = await db.get(User, user_id)
    if not target or target.status != "active" or await blocked_between(db, user.id, user_id):
        raise HTTPException(404, "User not found")
    prof = await db.get(Profile, user_id)
    if prof is None or (not prof.discoverable and user_id != user.id):
        raise HTTPException(404, "User not found")
    ident = await db.get(IdentityPreference, user_id)
    from ..services.candidates import Candidate
    from ..security import age_from_dob
    card = await serialize(db, user, Candidate(target, prof, ident, None, age_from_dob(target.date_of_birth)))
    my_prof = await db.get(Profile, user.id)
    comp = matching.compute(my_prof, prof)
    card["compatibility"] = {"score": comp.score, "reasons": comp.reasons, "signals": comp.signals}
    return card
