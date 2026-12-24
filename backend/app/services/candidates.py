from dataclasses import dataclass, field
from datetime import datetime, timezone

from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from ..models import (Block, Follow, IdentityPreference, Like, Location, Match, Pass, Profile,
                      ProfileMedia, User)
from ..security import age_from_dob
from . import embeddings, matching, storage


@dataclass
class Filters:
    age_min: int | None = None
    age_max: int | None = None
    intentions: list[str] = field(default_factory=list)
    interests: list[str] = field(default_factory=list)
    lifestyle: dict = field(default_factory=dict)
    verified_only: bool = False
    recently_active_hours: int | None = None
    max_distance_km: float | None = None
    genders: list[str] = field(default_factory=list)


@dataclass
class Candidate:
    user: User
    profile: Profile
    ident: IdentityPreference | None
    loc: Location | None
    age: int


async def excluded_ids(db: AsyncSession, me: int, *, include_swiped: bool) -> set[int]:
    ids: set[int] = {me}
    for blocker, blocked in (await db.execute(
            select(Block.blocker_id, Block.blocked_id).where(or_(Block.blocker_id == me, Block.blocked_id == me)))):
        ids.add(blocker if blocked == me else blocked)
    if include_swiped:
        ids |= set((await db.execute(select(Like.to_id).where(Like.from_id == me))).scalars())
        ids |= set((await db.execute(select(Pass.to_id).where(Pass.from_id == me))).scalars())
    return ids


async def find_candidates(db: AsyncSession, me: User, f: Filters, *, include_swiped: bool = False,
                          require_nearby: bool = False, limit: int = 200) -> list[Candidate]:
    from datetime import timedelta

    my_ident = await db.get(IdentityPreference, me.id)
    skip = await excluded_ids(db, me.id, include_swiped=include_swiped)

    q = (select(User, Profile, IdentityPreference, Location)
         .join(Profile, Profile.user_id == User.id)
         .outerjoin(IdentityPreference, IdentityPreference.user_id == User.id)
         .outerjoin(Location, Location.user_id == User.id)
         .where(User.status == "active", Profile.discoverable.is_(True), Profile.incognito.is_(False),
                Profile.onboarding_complete.is_(True), User.id.notin_(skip)))
    if f.intentions:
        q = q.where(Profile.relationship_intention.in_(f.intentions))
    if f.verified_only:
        q = q.where(Profile.verified.is_(True))
    if f.recently_active_hours:
        q = q.where(User.last_active_at >= datetime.now(timezone.utc) - timedelta(hours=f.recently_active_hours))
    if require_nearby:
        q = q.where(Location.nearby_enabled.is_(True))

    rows = (await db.execute(q.limit(5000))).all()
    order = await embeddings.nearest_ids(db, me.id)  # pgvector retrieval on PostgreSQL
    if order:
        rank = {uid: i for i, uid in enumerate(order)}
        rows.sort(key=lambda r: rank.get(r[0].id, 10**9))
    out: list[Candidate] = []
    for user, prof, ident, loc in rows:
        age = age_from_dob(user.date_of_birth)
        lo, hi = f.age_min or (my_ident.age_min if my_ident else 18), f.age_max or (my_ident.age_max if my_ident else 99)
        if not lo <= age <= hi:
            continue
        if not matching.mutual_interest(my_ident, ident) or not matching.age_ok(ident, age_from_dob(me.date_of_birth)):
            continue
        if f.genders and matching.gender_tags(ident) and not (matching.gender_tags(ident) & set(f.genders)):
            continue
        if f.interests and not (set(f.interests) & set(prof.interests or [])):
            continue
        if any((prof.lifestyle or {}).get(k) != v for k, v in f.lifestyle.items()):
            continue
        out.append(Candidate(user, prof, ident, loc, age))
        if len(out) >= limit:
            break
    return out


def visible(viewer_is_match: bool, setting: str | None) -> bool:
    setting = setting or "hidden"  # sensitive fields default to hidden — consent is opt-in
    return setting == "public" or (setting == "matches" and viewer_is_match)


async def is_match(db: AsyncSession, a: int, b: int) -> bool:
    lo, hi = sorted((a, b))
    return (await db.execute(select(Match.id).where(Match.user_a == lo, Match.user_b == hi))).first() is not None


async def serialize(db: AsyncSession, viewer: User, c: Candidate, *, matched: bool | None = None) -> dict:
    """Public card. Sensitive identity fields are omitted unless the owner opted to share them."""
    if matched is None:
        matched = await is_match(db, viewer.id, c.user.id)
    p, vis = c.profile, c.profile.visibility or {}
    media = (await db.execute(select(ProfileMedia).where(
        ProfileMedia.user_id == c.user.id, ProfileMedia.moderation_status != "rejected"
    ).order_by(ProfileMedia.position))).scalars().all()
    follow = (await db.execute(select(Follow.status).where(
        Follow.follower_id == viewer.id, Follow.followee_id == c.user.id))).scalar_one_or_none()
    data = {
        "id": c.user.id, "display_name": p.display_name, "age": c.age, "bio": p.bio,
        "relationship_intention": p.relationship_intention, "interests": p.interests or [],
        "verified": p.verified, "occupation": p.occupation, "prompts": p.prompts or [],
        "media": [{"id": m.id, "kind": m.kind, "url": storage.sign(m.storage_key)} for m in media
                  if m.moderation_status == "approved" or m.user_id == viewer.id],
        "lifestyle": p.lifestyle or {}, "values": (p.personality or {}).get("values", []),
        "follow_status": follow, "is_match": matched, "is_private": p.is_private,
        "boosted": bool(p.boosted_until and p.boosted_until.replace(tzinfo=p.boosted_until.tzinfo or timezone.utc) > datetime.now(timezone.utc)),
    }
    if c.ident:
        if visible(matched, vis.get("gender")):
            data["gender_identities"] = c.ident.gender_identities
        if visible(matched, vis.get("pronouns")):
            data["pronouns"] = c.ident.pronouns
        if visible(matched, vis.get("orientation")):
            data["orientations"] = c.ident.orientations
    return data
