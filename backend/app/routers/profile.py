from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from ..config import get_settings
from ..db import get_db
from ..models import IdentityPreference, Location, PersonalityResponse, Profile, ProfileMedia, User
from ..security import age_from_dob, current_user
from ..services import embeddings, entitlements, nearby, storage

router = APIRouter(prefix="/me", tags=["profile"])

GENDERS = {"woman", "man", "non_binary", "transgender", "self_described", "prefer_not_to_say"}
ORIENTATIONS = {"straight", "gay", "lesbian", "bisexual", "pansexual", "asexual", "queer",
                "self_described", "prefer_not_to_say"}
INTERESTED = {"woman", "man", "non_binary", "everyone"}
INTENTIONS = {"serious_relationship", "long_term_partner", "casual_dating", "friendship",
              "open_to_marriage", "still_exploring"}
VIS = Literal["public", "matches", "hidden"]


class ProfileIn(BaseModel):
    display_name: str | None = Field(None, min_length=1, max_length=60)
    bio: str | None = Field(None, max_length=600)
    height_cm: int | None = Field(None, ge=100, le=250)
    education: str | None = Field(None, max_length=80)
    occupation: str | None = Field(None, max_length=80)
    languages: list[str] | None = Field(None, max_length=10)
    relationship_intention: str | None = None
    interests: list[str] | None = Field(None, max_length=20)
    lifestyle: dict[str, str] | None = None
    personality: dict | None = None
    prompts: list[dict[str, str]] | None = Field(None, max_length=5)
    is_private: bool | None = None
    discoverable: bool | None = None
    incognito: bool | None = None


class IdentityIn(BaseModel):
    gender_identities: list[str] | None = None
    gender_self_described: str | None = Field(None, max_length=60)
    pronouns: str | None = Field(None, max_length=40)
    orientations: list[str] | None = None
    orientation_self_described: str | None = Field(None, max_length=60)
    interested_in: list[str] | None = None
    age_min: int | None = Field(None, ge=18, le=99)
    age_max: int | None = Field(None, ge=18, le=99)
    max_distance_km: int | None = Field(None, ge=1, le=500)
    # Consent controls: sensitive fields default to hidden until the user opts in.
    visibility: dict[Literal["gender", "orientation", "pronouns"], VIS] | None = None


class LocationIn(BaseModel):
    lat: float = Field(ge=-90, le=90)
    lng: float = Field(ge=-180, le=180)


class NearbyToggle(BaseModel):
    enabled: bool


class PersonalityIn(BaseModel):
    answers: dict[str, str]


class MediaIn(BaseModel):
    kind: Literal["photo", "video", "voice"]
    storage_key: str = Field(max_length=300)
    position: int = 0


def _check_subset(values, allowed, name):
    bad = set(values or []) - allowed
    if bad:
        raise HTTPException(422, f"Invalid {name}: {sorted(bad)}")


@router.get("")
async def get_me(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    prof = await db.get(Profile, user.id)
    ident = await db.get(IdentityPreference, user.id)
    loc = await db.get(Location, user.id)
    plan = await entitlements.plan_for(db, user)
    media = (await db.execute(select(ProfileMedia).where(ProfileMedia.user_id == user.id)
                              .order_by(ProfileMedia.position))).scalars().all()
    return {
        "id": user.id, "email": user.email, "age": age_from_dob(user.date_of_birth), "role": user.role,
        "tier": plan.tier,
        "profile": {c.name: getattr(prof, c.name) for c in Profile.__table__.columns if c.name != "updated_at"},
        "identity": {c.name: getattr(ident, c.name) for c in IdentityPreference.__table__.columns},
        "nearby_enabled": bool(loc and loc.nearby_enabled),
        "media": [{"id": m.id, "kind": m.kind, "url": storage.sign(m.storage_key), "status": m.moderation_status,
                   "position": m.position} for m in media],
        "limits": plan.limits, "features": plan.features,
    }


@router.patch("/profile")
async def update_profile(body: ProfileIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    prof = await db.get(Profile, user.id)
    data = body.model_dump(exclude_unset=True)
    if "relationship_intention" in data and data["relationship_intention"] is not None:
        _check_subset([data["relationship_intention"]], INTENTIONS, "relationship_intention")
    if data.get("incognito"):
        await entitlements.require_feature(db, user, "incognito")
    for k, v in data.items():
        if v is not None or k == "relationship_intention":
            setattr(prof, k, v)
    await embeddings.refresh(db, prof)
    await db.commit()
    return {"ok": True}


@router.patch("/identity")
async def update_identity(body: IdentityIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    ident = await db.get(IdentityPreference, user.id)
    prof = await db.get(Profile, user.id)
    data = body.model_dump(exclude_unset=True)
    _check_subset(data.get("gender_identities"), GENDERS, "gender_identities")
    _check_subset(data.get("orientations"), ORIENTATIONS, "orientations")
    _check_subset(data.get("interested_in"), INTERESTED, "interested_in")
    vis = data.pop("visibility", None)
    for k, v in data.items():
        setattr(ident, k, v)
    if ident.age_min > ident.age_max:
        raise HTTPException(422, "age_min must be <= age_max")
    if vis:
        prof.visibility = {**(prof.visibility or {}), **vis}
    await db.commit()
    return {"ok": True}


@router.put("/personality")
async def set_personality(body: PersonalityIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    existing = {r.question_key: r for r in (await db.execute(
        select(PersonalityResponse).where(PersonalityResponse.user_id == user.id))).scalars()}
    for k, v in body.answers.items():
        if k in existing:
            existing[k].answer = v[:200]
        else:
            db.add(PersonalityResponse(user_id=user.id, question_key=k[:60], answer=v[:200]))
    await db.commit()
    return {"ok": True}


@router.post("/complete-onboarding")
async def complete_onboarding(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    prof = await db.get(Profile, user.id)
    ident = await db.get(IdentityPreference, user.id)
    missing = [n for n, ok in {
        "relationship_intention": prof.relationship_intention,
        "interested_in": bool(ident.interested_in),
    }.items() if not ok]
    if missing:
        raise HTTPException(422, f"Missing required onboarding fields: {missing}")
    prof.onboarding_complete = True
    await db.commit()
    return {"ok": True}


@router.get("/chemistry-passport")
async def chemistry_passport(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    """Built only from what the user actually provided; empty sections are omitted."""
    prof = await db.get(Profile, user.id)
    answers = {r.question_key: r.answer for r in (await db.execute(
        select(PersonalityResponse).where(PersonalityResponse.user_id == user.id))).scalars()}
    sections = {}
    if prof.relationship_intention:
        sections["looking_for"] = prof.relationship_intention
    if prof.interests:
        sections["interests"] = prof.interests
    if (prof.personality or {}).get("values"):
        sections["values"] = prof.personality["values"]
    if prof.lifestyle:
        sections["lifestyle"] = prof.lifestyle
    if answers:
        sections["personality_answers"] = answers
    filled = sum(1 for v in [prof.bio, prof.interests, prof.relationship_intention, prof.prompts, answers] if v)
    return {"display_name": prof.display_name, "sections": sections, "completeness_pct": filled * 20}


@router.put("/location")
async def set_location(body: LocationIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    """Snaps to a coarse cell and discards the precise point."""
    cx, cy = nearby.to_cell(body.lat, body.lng)
    loc = await db.get(Location, user.id)
    if loc is None:
        db.add(Location(user_id=user.id, cell_x=cx, cell_y=cy, nearby_enabled=False))
    else:
        loc.cell_x, loc.cell_y = cx, cy
    await db.commit()
    return {"ok": True, "precision_km": round(get_settings().nearby_cell_deg * 111, 1)}


@router.put("/nearby")
async def toggle_nearby(body: NearbyToggle, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    loc = await db.get(Location, user.id)
    if loc is None:
        raise HTTPException(409, "Share an approximate location first")
    loc.nearby_enabled = body.enabled
    await db.commit()
    return {"nearby_enabled": loc.nearby_enabled}
