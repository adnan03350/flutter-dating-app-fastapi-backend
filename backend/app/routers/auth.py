from datetime import date

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, EmailStr, Field
from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..config import get_settings
from ..db import get_db
from ..models import (Block, Conversation, DeviceToken, Follow, IdentityPreference, Like, Location, Match,
                      Message, MessageRequest, Notification, PersonalityResponse, Profile, ProfileMedia,
                      Report, User)
from ..security import (age_from_dob, current_user, hash_password, make_token, rate_limit,
                        verify_password)

router = APIRouter(prefix="/auth", tags=["auth"])


class RegisterIn(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    date_of_birth: date
    display_name: str = Field(min_length=1, max_length=60)


class LoginIn(BaseModel):
    email: EmailStr
    password: str


class FirebaseRegisterIn(BaseModel):
    id_token: str
    date_of_birth: date
    display_name: str = Field(min_length=1, max_length=60)


def _check_age(dob: date) -> None:
    if age_from_dob(dob) < get_settings().min_age:
        raise HTTPException(403, f"You must be at least {get_settings().min_age} to use VEO")
    if dob.year < 1900:
        raise HTTPException(422, "Invalid date of birth")


async def _create_user(db: AsyncSession, **kw) -> User:
    name = kw.pop("display_name")
    user = User(**kw)
    db.add(user)
    await db.flush()
    db.add(Profile(user_id=user.id, display_name=name))
    db.add(IdentityPreference(user_id=user.id))
    await db.commit()
    return user


@router.post("/register", dependencies=[Depends(rate_limit("register", 10, 3600))])
async def register(body: RegisterIn, db: AsyncSession = Depends(get_db)):
    if get_settings().auth_mode != "local":
        raise HTTPException(404, "Use /auth/firebase/register")
    _check_age(body.date_of_birth)
    if (await db.execute(select(User.id).where(User.email == body.email.lower()))).first():
        raise HTTPException(409, "Email already registered")
    user = await _create_user(db, email=body.email.lower(), password_hash=hash_password(body.password),
                              date_of_birth=body.date_of_birth, display_name=body.display_name)
    return {"token": make_token(user.id), "user_id": user.id}


@router.post("/login", dependencies=[Depends(rate_limit("login", 10, 300))])
async def login(body: LoginIn, db: AsyncSession = Depends(get_db)):
    if get_settings().auth_mode != "local":
        raise HTTPException(404, "Use Firebase sign-in")
    user = (await db.execute(select(User).where(User.email == body.email.lower()))).scalar_one_or_none()
    if not user or not user.password_hash or not verify_password(body.password, user.password_hash):
        raise HTTPException(401, "Invalid credentials")
    if user.status != "active":
        raise HTTPException(403, "Account unavailable")
    return {"token": make_token(user.id), "user_id": user.id}


@router.post("/firebase/register", dependencies=[Depends(rate_limit("fbreg", 10, 3600))])
async def firebase_register(body: FirebaseRegisterIn, db: AsyncSession = Depends(get_db)):
    """Apple / Google / email sign-in all arrive as a Firebase ID token. The client then
    supplies the date of birth, enforced server-side."""
    s = get_settings()
    if s.auth_mode != "firebase" or not s.firebase_project_id:
        raise HTTPException(503, "Firebase auth is not configured")
    from google.auth.transport import requests as g_requests
    from google.oauth2 import id_token

    try:
        claims = id_token.verify_firebase_token(body.id_token, g_requests.Request(), audience=s.firebase_project_id)
    except Exception:
        raise HTTPException(401, "Invalid Firebase token")
    existing = (await db.execute(select(User).where(User.firebase_uid == claims["sub"]))).scalar_one_or_none()
    if existing:
        return {"user_id": existing.id}
    _check_age(body.date_of_birth)
    email = (claims.get("email") or f"{claims['sub']}@firebase.invalid").lower()
    user = await _create_user(db, email=email, firebase_uid=claims["sub"], date_of_birth=body.date_of_birth,
                              display_name=body.display_name)
    return {"user_id": user.id}


@router.get("/export")
async def export_data(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    """GDPR-style export of everything we hold about the caller."""
    prof = await db.get(Profile, user.id)
    ident = await db.get(IdentityPreference, user.id)
    msgs = (await db.execute(select(Message).where(Message.sender_id == user.id))).scalars().all()
    likes = (await db.execute(select(Like.to_id).where(Like.from_id == user.id))).scalars().all()
    return {
        "account": {"email": user.email, "date_of_birth": str(user.date_of_birth), "created_at": str(user.created_at)},
        "profile": {c.name: getattr(prof, c.name) for c in Profile.__table__.columns if c.name != "updated_at"},
        "identity": {c.name: getattr(ident, c.name) for c in IdentityPreference.__table__.columns},
        "sent_messages": [{"conversation_id": m.conversation_id, "body": m.body, "at": str(m.created_at)} for m in msgs],
        "likes_sent": list(likes),
    }


@router.delete("/me")
async def delete_account(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    """Hard-deletes personal data. Reports against others are retained (anonymised) for safety."""
    uid = user.id
    from ..models_v2 import Moment, Story, VerificationRecord
    from ..services import storage
    for model in (Story, Moment):
        for row in (await db.execute(select(model).where(model.user_id == uid))).scalars():
            storage.delete(row.media_key)
    for m in (await db.execute(select(ProfileMedia).where(ProfileMedia.user_id == uid))).scalars():
        storage.delete(m.storage_key)
    for v in (await db.execute(select(VerificationRecord).where(VerificationRecord.user_id == uid))).scalars():
        storage.delete(v.selfie_key)
    await db.execute(delete(Message).where(Message.sender_id == uid))
    await db.execute(delete(Follow).where((Follow.follower_id == uid) | (Follow.followee_id == uid)))
    await db.execute(delete(Like).where((Like.from_id == uid) | (Like.to_id == uid)))
    await db.execute(delete(Location).where(Location.user_id == uid))
    await db.execute(delete(ProfileMedia).where(ProfileMedia.user_id == uid))
    await db.execute(delete(Block).where((Block.blocker_id == uid) | (Block.blocked_id == uid)))
    from ..models_v2 import (Experience, Moment, MomentComment, MomentLike, MysterySession, ProfileEmbedding, Story,
                             StoryReaction, VerificationRecord, WalletBalance)
    my_moments = select(Moment.id).where(Moment.user_id == uid)
    my_stories = select(Story.id).where(Story.user_id == uid)
    await db.execute(delete(MomentLike).where((MomentLike.user_id == uid) | MomentLike.moment_id.in_(my_moments)))
    await db.execute(delete(MomentComment).where((MomentComment.user_id == uid) | MomentComment.moment_id.in_(my_moments)))
    await db.execute(delete(StoryReaction).where((StoryReaction.user_id == uid) | StoryReaction.story_id.in_(my_stories)))
    await db.execute(delete(Moment).where(Moment.user_id == uid))
    await db.execute(delete(Story).where(Story.user_id == uid))
    await db.execute(delete(VerificationRecord).where(VerificationRecord.user_id == uid))
    await db.execute(delete(WalletBalance).where(WalletBalance.user_id == uid))
    await db.execute(delete(ProfileEmbedding).where(ProfileEmbedding.user_id == uid))
    await db.execute(delete(MysterySession).where((MysterySession.user_a == uid) | (MysterySession.user_b == uid)))
    my_convs = select(Conversation.id).where((Conversation.user_a == uid) | (Conversation.user_b == uid))
    await db.execute(delete(Experience).where(Experience.conversation_id.in_(my_convs)))
    from ..models_v2 import DatePlan
    await db.execute(delete(DatePlan).where(DatePlan.conversation_id.in_(my_convs)))
    await db.execute(delete(Message).where(Message.conversation_id.in_(my_convs)))
    await db.execute(delete(Report).where(Report.reporter_id == uid))
    await db.execute(delete(Match).where((Match.user_a == uid) | (Match.user_b == uid)))
    await db.execute(delete(MessageRequest).where((MessageRequest.from_id == uid) | (MessageRequest.to_id == uid)))
    await db.execute(delete(Conversation).where((Conversation.user_a == uid) | (Conversation.user_b == uid)))
    await db.execute(delete(PersonalityResponse).where(PersonalityResponse.user_id == uid))
    await db.execute(delete(Notification).where(Notification.user_id == uid))
    await db.execute(delete(DeviceToken).where(DeviceToken.user_id == uid))
    await db.execute(delete(Profile).where(Profile.user_id == uid))
    await db.execute(delete(IdentityPreference).where(IdentityPreference.user_id == uid))
    user.status = "deleted"
    user.email = f"deleted-{uid}@deleted.invalid"
    user.password_hash = None
    user.firebase_uid = None
    await db.commit()
    return {"deleted": True}
