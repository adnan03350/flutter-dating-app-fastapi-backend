import json
from collections import defaultdict
from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field
from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..db import get_db, session_factory
from ..models import Conversation, Message, Profile, User
from ..models_v2 import MysterySession
from ..security import blocked_between, current_user, decode_token, rate_limit
from ..services.notify import notify

router = APIRouter(tags=["chat"])


class Hub:
    """In-process connection registry. For multi-instance deploys, fan out via Redis pub/sub."""

    def __init__(self):
        self.conns: dict[int, set[WebSocket]] = defaultdict(set)

    async def send(self, user_id: int, event: dict):
        for ws in list(self.conns.get(user_id, ())):
            try:
                await ws.send_text(json.dumps(event, default=str))
            except Exception:
                self.conns[user_id].discard(ws)

    def online(self, user_id: int) -> bool:
        return bool(self.conns.get(user_id))


hub = Hub()


class MessageIn(BaseModel):
    kind: Literal["text", "image", "voice", "gif"] = "text"
    body: str = Field("", max_length=2000)
    media_key: str | None = Field(None, max_length=300)


def _msg(m: Message) -> dict:
    return {"id": m.id, "conversation_id": m.conversation_id, "sender_id": m.sender_id, "kind": m.kind,
            "body": m.body, "media_key": m.media_key, "reactions": m.reactions, "created_at": m.created_at,
            "read_at": m.read_at}


async def _conv_for(db: AsyncSession, user: User, conv_id: int) -> Conversation:
    c = await db.get(Conversation, conv_id)
    if not c or user.id not in (c.user_a, c.user_b):  # authorization: participants only
        raise HTTPException(404, "Conversation not found")
    other = c.user_b if c.user_a == user.id else c.user_a
    if await blocked_between(db, user.id, other):
        raise HTTPException(403, "Conversation unavailable")
    return c


@router.get("/conversations")
async def conversations(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(Conversation).where(
        or_(Conversation.user_a == user.id, Conversation.user_b == user.id)))).scalars().all()
    out = []
    for c in rows:
        if user.id in (c.deleted_by or []):
            continue
        other = c.user_b if c.user_a == user.id else c.user_a
        if await blocked_between(db, user.id, other):
            continue
        p = await db.get(Profile, other)
        name, shown_id = (p.display_name if p else "Deleted user"), other
        if c.origin == "mystery":  # stay anonymous until both people consent to reveal
            ms = (await db.execute(select(MysterySession).where(
                MysterySession.user_a.in_([c.user_a, c.user_b]), MysterySession.user_b.in_([c.user_a, c.user_b])))).scalar_one_or_none()
            if ms and ms.status != "revealed":
                name, shown_id = f"Mystery #{ms.id}", None
        last = (await db.execute(select(Message).where(Message.conversation_id == c.id)
                                 .order_by(Message.id.desc()).limit(1))).scalar_one_or_none()
        unread = len((await db.execute(select(Message.id).where(
            Message.conversation_id == c.id, Message.sender_id != user.id, Message.read_at.is_(None)))).all())
        out.append({"id": c.id, "user_id": shown_id, "display_name": name, "origin": c.origin,
                    "last_message": _msg(last) if last else None, "unread": unread, "online": hub.online(other)})
    out.sort(key=lambda r: str(r["last_message"]["created_at"]) if r["last_message"] else "", reverse=True)
    return out


@router.get("/conversations/{conv_id}/messages")
async def history(conv_id: int, before_id: int | None = None, limit: int = 50, user: User = Depends(current_user),
                  db: AsyncSession = Depends(get_db)):
    await _conv_for(db, user, conv_id)
    q = select(Message).where(Message.conversation_id == conv_id)
    if before_id:
        q = q.where(Message.id < before_id)
    rows = (await db.execute(q.order_by(Message.id.desc()).limit(min(limit, 100)))).scalars().all()
    return [_msg(m) for m in reversed(rows)]


@router.post("/conversations/{conv_id}/messages", dependencies=[Depends(rate_limit("send", 120, 60))])
async def send(conv_id: int, body: MessageIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    c = await _conv_for(db, user, conv_id)
    if body.kind == "text" and not body.body.strip():
        raise HTTPException(422, "Empty message")
    if body.kind != "text" and not body.media_key:
        raise HTTPException(422, "media_key required")
    if body.media_key and not body.media_key.startswith(f"u/{user.id}/"):
        raise HTTPException(422, "media_key must be under your own prefix")
    m = Message(conversation_id=conv_id, sender_id=user.id, kind=body.kind, body=body.body, media_key=body.media_key)
    db.add(m)
    c.last_message_at = datetime.now(timezone.utc)
    c.deleted_by = []  # new message resurfaces the chat
    other = c.user_b if c.user_a == user.id else c.user_a
    await notify(db, other, "message", conversation_id=conv_id)
    await db.commit()
    await hub.send(other, {"type": "message", "message": _msg(m)})
    return _msg(m)


@router.post("/conversations/{conv_id}/read")
async def mark_read(conv_id: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    c = await _conv_for(db, user, conv_id)
    now = datetime.now(timezone.utc)
    for m in (await db.execute(select(Message).where(Message.conversation_id == conv_id,
                                                      Message.sender_id != user.id,
                                                      Message.read_at.is_(None)))).scalars():
        m.read_at = now
    await db.commit()
    other = c.user_b if c.user_a == user.id else c.user_a
    await hub.send(other, {"type": "read", "conversation_id": conv_id, "at": now.isoformat()})
    return {"ok": True}


class ReactionIn(BaseModel):
    emoji: str = Field(max_length=8)


@router.post("/messages/{msg_id}/react")
async def react(msg_id: int, body: ReactionIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    m = await db.get(Message, msg_id)
    if not m:
        raise HTTPException(404, "Message not found")
    await _conv_for(db, user, m.conversation_id)
    m.reactions = {**(m.reactions or {}), str(user.id): body.emoji}
    await db.commit()
    return _msg(m)


@router.delete("/conversations/{conv_id}")
async def delete_conversation(conv_id: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    c = await db.get(Conversation, conv_id)
    if not c or user.id not in (c.user_a, c.user_b):
        raise HTTPException(404, "Conversation not found")
    c.deleted_by = sorted(set(c.deleted_by or []) | {user.id})
    await db.commit()
    return {"ok": True}


@router.websocket("/ws")
async def ws_endpoint(ws: WebSocket, token: str):
    try:
        uid = decode_token(token)
    except HTTPException:
        await ws.close(code=4401)
        return
    async with session_factory()() as db:
        user = await db.get(User, uid)
        if not user or user.status != "active":
            await ws.close(code=4401)
            return
    await ws.accept()
    hub.conns[uid].add(ws)
    try:
        while True:
            data = json.loads(await ws.receive_text())
            if data.get("type") == "typing":  # relay typing indicators to the other participant only
                async with session_factory()() as db:
                    c = await db.get(Conversation, int(data.get("conversation_id", 0)))
                    if c and uid in (c.user_a, c.user_b):
                        other = c.user_b if c.user_a == uid else c.user_a
                        if not await blocked_between(db, uid, other):
                            await hub.send(other, {"type": "typing", "conversation_id": c.id, "user_id": uid})
            elif data.get("type") == "ping":
                await ws.send_text('{"type":"pong"}')
    except (WebSocketDisconnect, ValueError):
        pass
    finally:
        hub.conns[uid].discard(ws)
