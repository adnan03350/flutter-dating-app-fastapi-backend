"""Stories (24h) and Moments (posts). Visibility is enforced server-side on every read."""
from datetime import datetime, timedelta, timezone
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db
from ..models import Block, Follow, Match, Profile, User
from ..models_v2 import Moment, MomentComment, MomentLike, Story, StoryReaction
from ..security import blocked_between, current_user, rate_limit
from ..services import storage
from ..services.notify import notify

router = APIRouter(tags=["content"])


async def _relations(db: AsyncSession, me: int):
    """(blocked ids, followed ids, matched ids) for the viewer - three small queries, reused per request."""
    blocked = set()
    for a, b in (await db.execute(select(Block.blocker_id, Block.blocked_id).where(or_(Block.blocker_id == me, Block.blocked_id == me)))):
        blocked.add(b if a == me else a)
    followed = set((await db.execute(select(Follow.followee_id).where(Follow.follower_id == me, Follow.status == "active"))).scalars())
    matched = set()
    for a, b in (await db.execute(select(Match.user_a, Match.user_b).where(or_(Match.user_a == me, Match.user_b == me)))):
        matched.add(b if a == me else a)
    return blocked, followed, matched


def _media_owned(user: User, key: str) -> None:
    if not key.startswith(f"u/{user.id}/") or storage.is_private(key):
        raise HTTPException(422, "media_key must be one of your own uploads")


# ---------------- Stories ----------------
class StoryIn(BaseModel):
    media_key: str
    kind: Literal["photo", "video"]
    caption: str = Field("", max_length=200)
    visibility: Literal["public", "followers", "matches"] = "followers"


@router.post("/stories", dependencies=[Depends(rate_limit("story", 30, 3600))])
async def create_story(body: StoryIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    _media_owned(user, body.media_key)
    s = Story(user_id=user.id, expires_at=datetime.now(timezone.utc) + timedelta(hours=24), **body.model_dump())
    db.add(s)
    await db.commit()
    return {"id": s.id, "expires_at": s.expires_at}


@router.get("/stories")
async def story_feed(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    blocked, followed, matched = await _relations(db, user.id)
    now = datetime.now(timezone.utc)
    rows = (await db.execute(select(Story, Profile).join(Profile, Profile.user_id == Story.user_id)
                             .where(Story.expires_at > now).order_by(Story.created_at.desc()).limit(500))).all()
    groups: dict[int, dict] = {}
    for s, p in rows:
        uid = s.user_id
        ok = uid == user.id or (uid not in blocked and (
            s.visibility == "public" and p.discoverable or
            s.visibility == "followers" and (uid in followed or uid in matched) or
            s.visibility == "matches" and uid in matched))
        if not ok:
            continue
        g = groups.setdefault(uid, {"user_id": uid, "display_name": p.display_name, "stories": []})
        g["stories"].append({"id": s.id, "kind": s.kind, "url": storage.sign(s.media_key), "caption": s.caption,
                             "created_at": s.created_at, "expires_at": s.expires_at})
    return list(groups.values())


class ReactIn(BaseModel):
    emoji: str = Field(max_length=8)


@router.post("/stories/{sid}/react")
async def react_story(sid: int, body: ReactIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    feed = await story_feed(user, db)
    if not any(st["id"] == sid for g in feed for st in g["stories"]):
        raise HTTPException(404, "Story not found")  # same visibility rules as viewing
    s = await db.get(Story, sid)
    r = (await db.execute(select(StoryReaction).where(StoryReaction.story_id == sid, StoryReaction.user_id == user.id))).scalar_one_or_none()
    if r:
        r.emoji = body.emoji
    else:
        db.add(StoryReaction(story_id=sid, user_id=user.id, emoji=body.emoji))
        if s.user_id != user.id:
            await notify(db, s.user_id, "story_reaction", story=sid, from_user=user.id)
    await db.commit()
    return {"ok": True}


@router.delete("/stories/{sid}")
async def delete_story(sid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    s = await db.get(Story, sid)
    if not s or s.user_id != user.id:
        raise HTTPException(404, "Not found")
    storage.delete(s.media_key)
    await db.delete(s)
    await db.commit()
    return {"ok": True}


# ---------------- Moments ----------------
class MomentIn(BaseModel):
    media_key: str
    kind: Literal["photo", "video"]
    caption: str = Field("", max_length=500)


@router.post("/moments", dependencies=[Depends(rate_limit("moment", 30, 3600))])
async def create_moment(body: MomentIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    _media_owned(user, body.media_key)
    m = Moment(user_id=user.id, **body.model_dump())
    db.add(m)
    await db.commit()
    return {"id": m.id}


async def _moment_card(db: AsyncSession, m: Moment, p: Profile, me: int) -> dict:
    likes = await db.scalar(select(func.count()).select_from(MomentLike).where(MomentLike.moment_id == m.id))
    comments = await db.scalar(select(func.count()).select_from(MomentComment).where(MomentComment.moment_id == m.id))
    liked = (await db.execute(select(MomentLike.id).where(MomentLike.moment_id == m.id, MomentLike.user_id == me))).first() is not None
    return {"id": m.id, "user_id": m.user_id, "display_name": p.display_name, "kind": m.kind, "url": storage.sign(m.media_key),
            "caption": m.caption, "created_at": m.created_at, "likes": likes, "comments": comments, "liked_by_me": liked}


async def _can_see_moment(db, user: User, m: Moment, p: Profile) -> bool:
    if m.status != "visible":
        return False
    if m.user_id == user.id:
        return True
    if await blocked_between(db, user.id, m.user_id) or not p.discoverable:
        return False
    if p.is_private:
        return (await db.execute(select(Follow.id).where(Follow.follower_id == user.id, Follow.followee_id == m.user_id,
                                                         Follow.status == "active"))).first() is not None
    return True


@router.get("/moments")
async def moments_feed(before_id: int | None = None, limit: int = 20, user: User = Depends(current_user),
                       db: AsyncSession = Depends(get_db)):
    blocked, followed, _ = await _relations(db, user.id)
    q = (select(Moment, Profile).join(Profile, Profile.user_id == Moment.user_id)
         .where(Moment.status == "visible", Profile.discoverable.is_(True), Moment.user_id.notin_(blocked or {-1}),
                or_(Profile.is_private.is_(False), Moment.user_id.in_(followed or {-1}), Moment.user_id == user.id)))
    if before_id:
        q = q.where(Moment.id < before_id)
    rows = (await db.execute(q.order_by(Moment.id.desc()).limit(min(limit, 50)))).all()
    return [await _moment_card(db, m, p, user.id) for m, p in rows]


async def _moment(db, user, mid) -> tuple[Moment, Profile]:
    m = await db.get(Moment, mid)
    p = await db.get(Profile, m.user_id) if m else None
    if not m or not await _can_see_moment(db, user, m, p):
        raise HTTPException(404, "Moment not found")
    return m, p


@router.post("/moments/{mid}/like")
async def like_moment(mid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    m, _ = await _moment(db, user, mid)
    existing = (await db.execute(select(MomentLike).where(MomentLike.moment_id == mid, MomentLike.user_id == user.id))).scalar_one_or_none()
    if existing:
        await db.delete(existing)
    else:
        db.add(MomentLike(moment_id=mid, user_id=user.id))
        if m.user_id != user.id:
            await notify(db, m.user_id, "moment_like", moment=mid, from_user=user.id)
    await db.commit()
    return {"liked": existing is None}


class CommentIn(BaseModel):
    body: str = Field(min_length=1, max_length=500)


@router.post("/moments/{mid}/comments", dependencies=[Depends(rate_limit("comment", 60, 3600))])
async def comment(mid: int, body: CommentIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    m, _ = await _moment(db, user, mid)
    c = MomentComment(moment_id=mid, user_id=user.id, body=body.body)
    db.add(c)
    if m.user_id != user.id:
        await notify(db, m.user_id, "moment_comment", moment=mid, from_user=user.id)
    await db.commit()
    return {"id": c.id}


@router.get("/moments/{mid}/comments")
async def comments(mid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    await _moment(db, user, mid)
    blocked, _, _ = await _relations(db, user.id)
    rows = (await db.execute(select(MomentComment, Profile).join(Profile, Profile.user_id == MomentComment.user_id)
                             .where(MomentComment.moment_id == mid).order_by(MomentComment.id))).all()
    return [{"id": c.id, "user_id": c.user_id, "display_name": p.display_name, "body": c.body, "created_at": c.created_at}
            for c, p in rows if c.user_id not in blocked]


@router.delete("/moments/{mid}")
async def delete_moment(mid: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    m = await db.get(Moment, mid)
    if not m or m.user_id != user.id:
        raise HTTPException(404, "Not found")
    storage.delete(m.media_key)
    await db.delete(m)
    await db.commit()
    return {"ok": True}
