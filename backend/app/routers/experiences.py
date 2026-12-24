"""Optional interactive experiences between two people who already share a conversation."""
import random
from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import Conversation, Message, User
from ..models_v2 import DatePlan, Experience
from ..security import blocked_between, current_user
from ..services import entitlements
from ..services.notify import notify

router = APIRouter(tags=["experiences"])

THIS_OR_THAT = [
    ["Beach holiday", "Mountain cabin"], ["Early bird", "Night owl"], ["Cook at home", "Dine out"],
    ["Road trip", "Flight"], ["City break", "Countryside"], ["Movie night", "Game night"],
    ["Coffee", "Tea"], ["Spontaneous plans", "Planned itinerary"], ["Sunrise", "Sunset"],
    ["Dogs", "Cats"], ["Music festival", "Quiet concert"], ["Text", "Call"],
]


async def _conv(db: AsyncSession, user: User, cid: int) -> Conversation:
    c = await db.get(Conversation, cid)
    if not c or user.id not in (c.user_a, c.user_b):
        raise HTTPException(404, "Conversation not found")
    other = c.user_b if c.user_a == user.id else c.user_a
    if await blocked_between(db, user.id, other):
        raise HTTPException(403, "Conversation unavailable")
    return c


def _other(c: Conversation, uid: int) -> int:
    return c.user_b if c.user_a == uid else c.user_a


def _view(e: Experience, uid: int) -> dict:
    st = dict(e.state)
    if e.kind == "this_or_that":
        answers = st.get("answers", {})
        both = len(answers) == 2
        mine = answers.get(str(uid), {})
        theirs = answers.get(str(next((k for k in answers if k != str(uid)), "")), {})
        st = {"questions": st["questions"], "my_answers": mine, "answered_by_other": bool(theirs) or False}
        if both:
            same = [q for q in mine if mine[q] == theirs.get(q)]
            st.update(their_answers=theirs, same_count=len(same), total=len(mine))
    elif e.kind == "two_truths":
        st = {k: v for k, v in st.items() if k != "lie_index" or e.status == "done" or e.created_by == uid}
        st["is_author"] = e.created_by == uid
    return {"id": e.id, "kind": e.kind, "status": e.status, "created_by": e.created_by, "state": st}


class StartIn(BaseModel):
    kind: Literal["this_or_that", "two_truths", "bucket_list"]
    statements: list[str] | None = Field(None, min_length=3, max_length=3)
    lie_index: int | None = Field(None, ge=0, le=2)


@router.post("/conversations/{cid}/experiences")
async def start(cid: int, body: StartIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    c = await _conv(db, user, cid)
    if body.kind == "this_or_that":
        state = {"questions": random.sample(THIS_OR_THAT, 5), "answers": {}}
    elif body.kind == "two_truths":
        if not body.statements or body.lie_index is None:
            raise HTTPException(422, "Provide 3 statements and lie_index")
        state = {"statements": [s[:200] for s in body.statements], "lie_index": body.lie_index, "guess": None}
    else:
        state = {"items": []}
    e = Experience(conversation_id=cid, kind=body.kind, created_by=user.id, state=state)
    db.add(e)
    await notify(db, _other(c, user.id), "experience", experience=body.kind, conversation_id=cid)
    await db.commit()
    return _view(e, user.id)


@router.get("/conversations/{cid}/experiences")
async def list_experiences(cid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    await _conv(db, user, cid)
    rows = (await db.execute(select(Experience).where(Experience.conversation_id == cid).order_by(Experience.id.desc()))).scalars()
    return [_view(e, user.id) for e in rows]


class AnswerIn(BaseModel):
    answers: dict[int, int] | None = None  # this_or_that: question index -> 0/1
    guess: int | None = Field(None, ge=0, le=2)  # two_truths
    item: str | None = Field(None, max_length=120)  # bucket_list add
    done_index: int | None = None  # bucket_list toggle


@router.post("/experiences/{eid}/respond")
async def respond(eid: int, body: AnswerIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    e = await db.get(Experience, eid)
    if not e:
        raise HTTPException(404, "Not found")
    await _conv(db, user, e.conversation_id)
    st = dict(e.state)
    if e.kind == "this_or_that":
        if not body.answers or set(body.answers) - set(range(len(st["questions"]))) or any(v not in (0, 1) for v in body.answers.values()):
            raise HTTPException(422, "Invalid answers")
        st["answers"] = {**st["answers"], str(user.id): {str(k): v for k, v in body.answers.items()}}
        if len(st["answers"]) == 2:
            e.status = "done"
    elif e.kind == "two_truths":
        if e.created_by == user.id or body.guess is None or st.get("guess") is not None:
            raise HTTPException(409, "Only the other person can guess, once")
        st["guess"] = body.guess
        st["correct"] = body.guess == st["lie_index"]
        e.status = "done"
    else:
        items = list(st["items"])
        if body.item:
            if len(items) >= 30:
                raise HTTPException(409, "Bucket list is full")
            items.append({"text": body.item, "by": user.id, "done": False})
        if body.done_index is not None and 0 <= body.done_index < len(items):
            items[body.done_index] = {**items[body.done_index], "done": not items[body.done_index]["done"]}
        st["items"] = items
    e.state = st
    await db.commit()
    return _view(e, user.id)


# ---------------- Date planner ----------------
class PlanIn(BaseModel):
    title: str = Field(min_length=1, max_length=100)
    place: str = Field("", max_length=150)
    when_at: datetime


@router.post("/conversations/{cid}/date-plans")
async def propose(cid: int, body: PlanIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    c = await _conv(db, user, cid)
    when = body.when_at if body.when_at.tzinfo else body.when_at.replace(tzinfo=timezone.utc)
    if when < datetime.now(timezone.utc):
        raise HTTPException(422, "Pick a time in the future")
    p = DatePlan(conversation_id=cid, proposer_id=user.id, title=body.title, place=body.place, when_at=when)
    db.add(p)
    await notify(db, _other(c, user.id), "date_plan", conversation_id=cid)
    await db.commit()
    return {"id": p.id, "status": p.status}


@router.get("/conversations/{cid}/date-plans")
async def plans(cid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    await _conv(db, user, cid)
    rows = (await db.execute(select(DatePlan).where(DatePlan.conversation_id == cid).order_by(DatePlan.when_at))).scalars()
    return [{"id": p.id, "title": p.title, "place": p.place, "when_at": p.when_at, "status": p.status,
             "proposer_id": p.proposer_id} for p in rows]


@router.post("/date-plans/{pid}/{decision}")
async def decide_plan(pid: int, decision: str, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    p = await db.get(DatePlan, pid)
    if not p:
        raise HTTPException(404, "Not found")
    await _conv(db, user, p.conversation_id)
    if p.proposer_id == user.id or p.status != "proposed" or decision not in ("accept", "decline"):
        raise HTTPException(409, "Only the other person can accept or decline a proposed plan")
    p.status = "accepted" if decision == "accept" else "declined"
    await notify(db, p.proposer_id, "date_plan_" + p.status, conversation_id=p.conversation_id)
    await db.commit()
    return {"status": p.status}


# ---------------- Love notes ----------------
class NoteIn(BaseModel):
    body: str = Field(min_length=1, max_length=600)
    premium: bool = False


@router.post("/conversations/{cid}/love-notes")
async def love_note(cid: int, body: NoteIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    c = await _conv(db, user, cid)
    if body.premium:  # premium styling: Gold feature or a purchased pack
        plan = await entitlements.plan_for(db, user)
        if "premium_love_notes" not in plan.features:
            from .wallet import spend
            await spend(db, user, "love_note")
    m = Message(conversation_id=cid, sender_id=user.id, kind="text", body="💌 " + body.body)
    db.add(m)
    c.last_message_at = datetime.now(timezone.utc)
    await notify(db, _other(c, user.id), "message", conversation_id=cid)
    await db.commit()
    return {"id": m.id}
