from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import delete, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import Block, Conversation, Follow, Match, MessageRequest, Message, Profile, Report, User
from ..security import blocked_between, current_user, rate_limit
from ..services import entitlements
from ..services.notify import notify

router = APIRouter(tags=["social"])


async def _active_target(db: AsyncSession, me: User, uid: int) -> User:
    t = await db.get(User, uid)
    if not t or t.status != "active" or uid == me.id or await blocked_between(db, me.id, uid):
        raise HTTPException(404, "User not found")
    return t


# ---------------- Follows ----------------
@router.post("/follow/{user_id}")
async def follow(user_id: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    await _active_target(db, user, user_id)
    prof = await db.get(Profile, user_id)
    existing = (await db.execute(select(Follow).where(
        Follow.follower_id == user.id, Follow.followee_id == user_id))).scalar_one_or_none()
    if existing:
        return {"status": existing.status}
    status = "pending" if prof and prof.is_private else "active"
    db.add(Follow(follower_id=user.id, followee_id=user_id, status=status))
    await notify(db, user_id, "follow_request" if status == "pending" else "follow", from_user=user.id)
    await db.commit()
    return {"status": status}


@router.delete("/follow/{user_id}")
async def unfollow(user_id: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    await db.execute(delete(Follow).where(Follow.follower_id == user.id, Follow.followee_id == user_id))
    await db.commit()
    return {"status": None}


@router.get("/follow/requests")
async def follow_requests(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(Follow, Profile).join(Profile, Profile.user_id == Follow.follower_id).where(
        Follow.followee_id == user.id, Follow.status == "pending"))).all()
    return [{"user_id": f.follower_id, "display_name": p.display_name} for f, p in rows]


@router.post("/follow/requests/{user_id}/{decision}")
async def decide_follow(user_id: int, decision: str, user: User = Depends(current_user),
                        db: AsyncSession = Depends(get_db)):
    f = (await db.execute(select(Follow).where(Follow.follower_id == user_id, Follow.followee_id == user.id,
                                               Follow.status == "pending"))).scalar_one_or_none()
    if not f:
        raise HTTPException(404, "No pending request")
    if decision == "approve":
        f.status = "active"
        await notify(db, user_id, "follow_approved", from_user=user.id)
    elif decision == "decline":
        await db.delete(f)
    else:
        raise HTTPException(422, "decision must be approve or decline")
    await db.commit()
    return {"ok": True}


async def _list_follow(db, me: User, column, other_column):
    rows = (await db.execute(select(Follow, Profile).join(Profile, Profile.user_id == other_column).where(
        column == me.id, Follow.status == "active"))).all()
    return [{"user_id": (f.follower_id if column is Follow.followee_id else f.followee_id),
             "display_name": p.display_name} for f, p in rows]


@router.get("/followers")
async def followers(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    return await _list_follow(db, user, Follow.followee_id, Follow.follower_id)


@router.get("/following")
async def following(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    return await _list_follow(db, user, Follow.follower_id, Follow.followee_id)


# ---------------- Message requests ----------------
class RequestIn(BaseModel):
    message: str = Field(min_length=1, max_length=500)


def _pair(a: int, b: int) -> tuple[int, int]:
    return (a, b) if a < b else (b, a)


@router.post("/message-requests/{user_id}", dependencies=[Depends(rate_limit("msgreq", 30, 3600))])
async def send_request(user_id: int, body: RequestIn, user: User = Depends(current_user),
                       db: AsyncSession = Depends(get_db)):
    await _active_target(db, user, user_id)
    lo, hi = _pair(user.id, user_id)
    if (await db.execute(select(Match.id).where(Match.user_a == lo, Match.user_b == hi))).first():
        raise HTTPException(409, "You are matched — message them directly")
    if (await db.execute(select(Conversation.id).where(Conversation.user_a == lo, Conversation.user_b == hi))).first():
        raise HTTPException(409, "A conversation already exists")
    existing = (await db.execute(select(MessageRequest).where(
        MessageRequest.from_id == user.id, MessageRequest.to_id == user_id))).scalar_one_or_none()
    if existing:
        raise HTTPException(409, f"Request already {existing.status}")  # declined is permanent: no re-spam
    # Daily cap applies on every plan — premium never buys unrestricted unsolicited messaging.
    await entitlements.consume(db, user, "message_requests_per_day", "message_requests")
    req = MessageRequest(from_id=user.id, to_id=user_id, first_message=body.message)
    db.add(req)
    await notify(db, user_id, "message_request", from_user=user.id)
    await db.commit()
    return {"id": req.id, "status": "pending"}


@router.get("/message-requests")
async def inbox(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(MessageRequest, Profile).join(Profile, Profile.user_id == MessageRequest.from_id)
                             .where(MessageRequest.to_id == user.id, MessageRequest.status == "pending")
                             .order_by(MessageRequest.created_at.desc()))).all()
    out = []
    for r, p in rows:
        if not await blocked_between(db, user.id, r.from_id):
            out.append({"id": r.id, "from_id": r.from_id, "display_name": p.display_name,
                        "message": r.first_message, "created_at": r.created_at})
    return out


@router.post("/message-requests/{req_id}/{decision}")
async def decide_request(req_id: int, decision: str, user: User = Depends(current_user),
                         db: AsyncSession = Depends(get_db)):
    r = await db.get(MessageRequest, req_id)
    if not r or r.to_id != user.id or r.status != "pending":
        raise HTTPException(404, "Request not found")
    if decision == "accept":
        lo, hi = _pair(r.from_id, r.to_id)
        conv = Conversation(user_a=lo, user_b=hi, origin="request")
        db.add(conv)
        await db.flush()
        db.add(Message(conversation_id=conv.id, sender_id=r.from_id, body=r.first_message))
        r.status = "accepted"
        await notify(db, r.from_id, "request_accepted", by=user.id)
    elif decision in ("decline", "ignore"):
        r.status = "declined" if decision == "decline" else "ignored"
    else:
        raise HTTPException(422, "decision must be accept, decline or ignore")
    await db.commit()
    return {"status": r.status}


# ---------------- Safety ----------------
@router.post("/block/{user_id}")
async def block(user_id: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    if user_id == user.id:
        raise HTTPException(422, "Cannot block yourself")
    if not (await db.execute(select(Block.id).where(Block.blocker_id == user.id, Block.blocked_id == user_id))).first():
        db.add(Block(blocker_id=user.id, blocked_id=user_id))
    await db.execute(delete(Follow).where(
        or_((Follow.follower_id == user.id) & (Follow.followee_id == user_id),
            (Follow.follower_id == user_id) & (Follow.followee_id == user.id))))
    await db.commit()
    return {"blocked": True}


@router.get("/blocks")
async def list_blocks(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(Block, Profile).join(Profile, Profile.user_id == Block.blocked_id, isouter=True)
                             .where(Block.blocker_id == user.id).order_by(Block.id.desc()))).all()
    return [{"user_id": b.blocked_id, "display_name": p.display_name if p else "Deleted user"} for b, p in rows]


@router.delete("/block/{user_id}")
async def unblock(user_id: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    await db.execute(delete(Block).where(Block.blocker_id == user.id, Block.blocked_id == user_id))
    await db.commit()
    return {"blocked": False}


class ReportIn(BaseModel):
    reason: str = Field(max_length=40)
    details: str = Field("", max_length=1000)
    context: str = Field("", max_length=40)  # e.g. moment:12, story:3, chat:7, mystery:2


@router.post("/report/{user_id}", dependencies=[Depends(rate_limit("report", 20, 3600))])
async def report(user_id: int, body: ReportIn, user: User = Depends(current_user),
                 db: AsyncSession = Depends(get_db)):
    if user_id == user.id or not await db.get(User, user_id):
        raise HTTPException(404, "User not found")
    db.add(Report(reporter_id=user.id, target_user_id=user_id, reason=body.reason, details=body.details, context=body.context))
    await db.commit()
    return {"ok": True}


@router.get("/notifications")
async def notifications(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    from ..models import Notification
    rows = (await db.execute(select(Notification).where(Notification.user_id == user.id)
                             .order_by(Notification.created_at.desc()).limit(100))).scalars().all()
    return [{"id": n.id, "kind": n.kind, "data": n.data, "read": n.read, "created_at": n.created_at} for n in rows]
