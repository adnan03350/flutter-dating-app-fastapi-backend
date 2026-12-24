from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from fastapi.responses import Response
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from ..config import get_settings
from ..db import get_db
from ..models import Profile, ProfileMedia, User
from ..models_v2 import VerificationRecord
from ..security import current_user, rate_limit
from ..services import storage
from ..services.notify import notify

router = APIRouter(tags=["media"])

PURPOSES = ("profile", "story", "moment", "chat", "verification")


async def _read_validated(file: UploadFile) -> tuple[bytes, str, str]:
    limit = get_settings().media_max_bytes
    data = await file.read(limit + 1)
    if len(data) > limit:
        raise HTTPException(413, "File too large")
    sniffed = storage.sniff(data)
    if not sniffed:
        raise HTTPException(415, "Unsupported file type")  # content sniffed, not trusting client mime/extension
    return data, sniffed[0], sniffed[1]


@router.post("/media/upload", dependencies=[Depends(rate_limit("upload", 60, 3600))])
async def upload(file: UploadFile = File(...), purpose: Literal["profile", "story", "moment", "chat", "verification"] = Form(...),
                 user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    data, ext, mime = await _read_validated(file)
    kind = storage.kind_of(mime)
    if kind == "voice" and purpose not in ("profile", "chat"):
        raise HTTPException(422, "Voice clips are only allowed on profiles and in chat")
    if purpose == "verification" and kind != "photo":
        raise HTTPException(422, "Verification requires a photo")
    key = storage.new_key(user.id, ext, private=purpose == "verification")
    if get_settings().storage_backend == "s3":
        raise HTTPException(501, "Direct upload is disabled for S3; use presigned PUT")  # pragma: no cover
    storage.save_local(key, data)
    out = {"key": key, "kind": kind}
    if purpose == "profile":
        n = len((await db.execute(select(ProfileMedia.id).where(ProfileMedia.user_id == user.id))).all())
        if n >= 12:
            storage.delete(key)
            raise HTTPException(409, "Media limit reached (12)")
        m = ProfileMedia(user_id=user.id, kind=kind, storage_key=key, position=n)  # pending moderation
        db.add(m)
        await db.commit()
        out["id"] = m.id
        out["url"] = storage.sign(key)
        out["moderation_status"] = m.moderation_status
    return out


@router.get("/media/file")
async def media_file(key: str, exp: int, sig: str):
    if not storage.verify_signed(key, exp, sig) or storage.is_private(key):
        raise HTTPException(403, "Link expired or invalid")
    data = storage.read_local(key)
    mime = (storage.sniff(data) or ("", "application/octet-stream"))[1]
    return Response(data, media_type=mime, headers={"Cache-Control": "private, max-age=300",
                                                    "X-Content-Type-Options": "nosniff"})


class OrderIn(BaseModel):
    ids: list[int]


@router.put("/me/media/order")
async def reorder(body: OrderIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    rows = {m.id: m for m in (await db.execute(select(ProfileMedia).where(ProfileMedia.user_id == user.id))).scalars()}
    if set(body.ids) != set(rows):
        raise HTTPException(422, "ids must list all of your media exactly once")
    for pos, mid in enumerate(body.ids):
        rows[mid].position = pos
    await db.commit()
    return {"ok": True}


@router.delete("/me/media/{media_id}")
async def delete_media(media_id: int, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    m = await db.get(ProfileMedia, media_id)
    if not m or m.user_id != user.id:
        raise HTTPException(404, "Not found")
    storage.delete(m.storage_key)
    await db.delete(m)
    await db.commit()
    return {"ok": True}


# ---------------- Selfie verification ----------------
@router.post("/me/verification", dependencies=[Depends(rate_limit("verify", 5, 86400))])
async def submit_verification(file: UploadFile = File(...), user: User = Depends(current_user),
                              db: AsyncSession = Depends(get_db)):
    prof = await db.get(Profile, user.id)
    if prof.verified:
        raise HTTPException(409, "Already verified")
    pending = (await db.execute(select(VerificationRecord.id).where(
        VerificationRecord.user_id == user.id, VerificationRecord.status == "pending"))).first()
    if pending:
        raise HTTPException(409, "A verification is already under review")
    data, ext, mime = await _read_validated(file)
    if not mime.startswith("image/"):
        raise HTTPException(422, "Selfie must be an image")
    key = storage.new_key(user.id, ext, private=True)
    storage.save_local(key, data)
    rec = VerificationRecord(user_id=user.id, selfie_key=key)
    db.add(rec)
    await db.commit()
    return {"status": "pending"}


@router.get("/me/verification")
async def verification_status(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    prof = await db.get(Profile, user.id)
    rec = (await db.execute(select(VerificationRecord).where(VerificationRecord.user_id == user.id)
                            .order_by(VerificationRecord.id.desc()).limit(1))).scalar_one_or_none()
    # Never returns the selfie key/URL.
    return {"verified": prof.verified, "status": rec.status if rec else None, "note": rec.note if rec else ""}


async def review_verification(db: AsyncSession, reviewer: User, rec_id: int, approve: bool, note: str = ""):
    rec = await db.get(VerificationRecord, rec_id)
    if not rec or rec.status != "pending":
        raise HTTPException(404, "No pending verification")
    rec.status = "approved" if approve else "rejected"
    rec.reviewer_id, rec.note, rec.reviewed_at = reviewer.id, note[:300], datetime.now(timezone.utc)
    if approve:
        (await db.get(Profile, rec.user_id)).verified = True
    await notify(db, rec.user_id, "verification", approved=approve)
    return rec
