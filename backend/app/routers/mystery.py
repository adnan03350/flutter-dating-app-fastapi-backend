"""Mystery Connections: personality-first introductions with consent-gated photo reveal.

A session shows an anonymous clue card (shared interests, goals, decade, prompt/personality answers) - no name,
photos, or exact age. Both people must express interest to open a chat (shown as 'Mystery #id'), and photos/names
are exchanged only when BOTH explicitly consent to reveal."""
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import Block, Conversation, IdentityPreference, PersonalityResponse, Profile, Report, User
from ..models_v2 import MysterySession
from ..security import blocked_between, current_user, age_from_dob
from ..services import entitlements, matching
from ..services.candidates import Filters, find_candidates, serialize, Candidate
from ..services.notify import notify

router = APIRouter(prefix="/mystery", tags=["mystery"])


async def _clues(db: AsyncSession, viewer: Profile, other_id: int) -> dict:
    other = await db.get(Profile, other_id)
    u = await db.get(User, other_id)
    age = age_from_dob(u.date_of_birth)
    answers = {r.question_key: r.answer for r in (await db.execute(
        select(PersonalityResponse).where(PersonalityResponse.user_id == other_id))).scalars()}
    comp = matching.compute(viewer, other)
    return {
        "decade": f"{age // 10 * 10}s",
        "looking_for": other.relationship_intention,
        "interests": other.interests or [],
        "values": (other.personality or {}).get("values", []),
        "answers": answers,
        "prompt": (other.prompts or [None])[0],
        "why": comp.reasons,
    }


def _side(s: MysterySession, uid: int):
    me_a = s.user_a == uid
    return (me_a, s.user_b if me_a else s.user_a)


async def _view(db: AsyncSession, s: MysterySession, uid: int) -> dict:
    me_a, other_id = _side(s, uid)
    mine = await db.get(Profile, uid)
    out = {
        "id": s.id, "status": s.status, "clues": await _clues(db, mine, other_id),
        "i_am_interested": s.a_interested if me_a else s.b_interested,
        "they_are_interested": (s.b_interested if me_a else s.a_interested) if s.status != "active" else None,
        "i_consented_reveal": s.a_reveal if me_a else s.b_reveal,
        "conversation_id": None,
    }
    if s.status in ("matched", "revealed"):
        lo, hi = sorted((s.user_a, s.user_b))
        c = (await db.execute(select(Conversation).where(Conversation.user_a == lo, Conversation.user_b == hi))).scalar_one_or_none()
        out["conversation_id"] = c.id if c else None
    if s.status == "revealed":
        u, p, ident = await db.get(User, other_id), await db.get(Profile, other_id), await db.get(IdentityPreference, other_id)
        out["revealed"] = await serialize(db, await db.get(User, uid), Candidate(u, p, ident, None, age_from_dob(u.date_of_birth)))
    return out


@router.post("/start")
async def start(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    await entitlements.require_feature(db, user, "mystery_connections")
    taken = set()
    for s in (await db.execute(select(MysterySession).where(or_(MysterySession.user_a == user.id, MysterySession.user_b == user.id)))).scalars():
        taken.add(s.user_b if s.user_a == user.id else s.user_a)
    active = [s for s in (await db.execute(select(MysterySession).where(
        or_(MysterySession.user_a == user.id, MysterySession.user_b == user.id), MysterySession.status == "active"))).scalars()]
    if len(active) >= 5:
        raise HTTPException(409, "Finish or close an open mystery first (max 5 at a time)")
    me = await db.get(Profile, user.id)
    pool = [c for c in await find_candidates(db, user, Filters(), include_swiped=True) if c.user.id not in taken]
    if not pool:
        raise HTTPException(404, "No new mystery connections available right now")
    best = max(pool, key=lambda c: (matching.compute(me, c.profile).score, c.user.last_active_at))
    s = MysterySession(user_a=user.id, user_b=best.user.id)
    db.add(s)
    await db.commit()
    return await _view(db, s, user.id)


async def _mine(db, user, sid) -> MysterySession:
    s = await db.get(MysterySession, sid)
    if not s or user.id not in (s.user_a, s.user_b):
        raise HTTPException(404, "Not found")
    other = s.user_b if s.user_a == user.id else s.user_a
    if s.status == "closed" or await blocked_between(db, user.id, other):
        raise HTTPException(404, "Not found")
    return s


@router.get("")
async def list_sessions(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(MysterySession).where(
        or_(MysterySession.user_a == user.id, MysterySession.user_b == user.id), MysterySession.status != "closed")
        .order_by(MysterySession.id.desc()))).scalars().all()
    out = []
    for s in rows:
        other = s.user_b if s.user_a == user.id else s.user_a
        # The recipient only sees a session once the initiator expressed interest (no unsolicited exposure).
        if s.user_b == user.id and not s.a_interested:
            continue
        if not await blocked_between(db, user.id, other):
            out.append(await _view(db, s, user.id))
    return out


@router.post("/{sid}/interest")
async def interest(sid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    s = await _mine(db, user, sid)
    if s.status != "active":
        raise HTTPException(409, "Already decided")
    me_a, other = _side(s, user.id)
    if me_a:
        s.a_interested = True
    else:
        if not s.a_interested:
            raise HTTPException(404, "Not found")
        s.b_interested = True
    if s.a_interested and s.b_interested:
        s.status = "matched"
        lo, hi = sorted((s.user_a, s.user_b))
        if not (await db.execute(select(Conversation.id).where(Conversation.user_a == lo, Conversation.user_b == hi))).first():
            db.add(Conversation(user_a=lo, user_b=hi, origin="mystery"))
        await notify(db, s.user_a, "mystery_match", session=s.id)
        await notify(db, s.user_b, "mystery_match", session=s.id)
    elif me_a:
        await notify(db, other, "mystery_invite", session=s.id)
    await db.commit()
    return await _view(db, s, user.id)


@router.post("/{sid}/reveal")
async def reveal(sid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    """Consent to reveal your photos/name. Takes effect only when the other person consents too."""
    s = await _mine(db, user, sid)
    if s.status not in ("matched", "revealed"):
        raise HTTPException(409, "Reveal is available after you both show interest")
    if s.user_a == user.id:
        s.a_reveal = True
    else:
        s.b_reveal = True
    if s.a_reveal and s.b_reveal:
        s.status = "revealed"
        await notify(db, s.user_a, "mystery_revealed", session=s.id)
        await notify(db, s.user_b, "mystery_revealed", session=s.id)
    await db.commit()
    return await _view(db, s, user.id)


@router.post("/{sid}/close")
async def close(sid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    s = await _mine(db, user, sid)
    s.status = "closed"
    await db.commit()
    return {"ok": True}


class MysteryReport(BaseModel):
    reason: str = Field(max_length=40)
    details: str = Field("", max_length=1000)


@router.post("/{sid}/report")
async def report(sid: int, body: MysteryReport, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    """Report someone without learning who they are; moderators see the real account."""
    s = await db.get(MysterySession, sid)
    if not s or user.id not in (s.user_a, s.user_b):
        raise HTTPException(404, "Not found")
    target = s.user_b if s.user_a == user.id else s.user_a
    db.add(Report(reporter_id=user.id, target_user_id=target, reason=body.reason, details=body.details, context=f"mystery:{sid}"))
    s.status = "closed"
    await db.commit()
    return {"ok": True}


@router.post("/{sid}/block")
async def block(sid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    s = await db.get(MysterySession, sid)
    if not s or user.id not in (s.user_a, s.user_b):
        raise HTTPException(404, "Not found")
    target = s.user_b if s.user_a == user.id else s.user_a
    if not (await db.execute(select(Block.id).where(Block.blocker_id == user.id, Block.blocked_id == target))).first():
        db.add(Block(blocker_id=user.id, blocked_id=target))
    s.status = "closed"
    await db.commit()
    return {"ok": True}
