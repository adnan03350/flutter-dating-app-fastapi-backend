"""AI Match Concierge: natural language -> structured filters -> real DB candidates.

The deterministic parser below always works offline. When LLM_PROVIDER is configured the same
filter schema can be produced by an LLM instead (see parse_with_llm); either way results come only
from the database, pass the same privacy/visibility checks, and carry transparent reasons."""
import re

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from ..config import get_settings
from ..db import get_db
from ..models import Location, Profile, User
from ..security import current_user, rate_limit
from ..services import entitlements, matching, nearby
from ..services.candidates import Filters, find_candidates, serialize

router = APIRouter(prefix="/concierge", tags=["concierge"])

INTENT_WORDS = {
    "serious_relationship": ["serious", "relationship"],
    "long_term_partner": ["long-term", "long term", "partner"],
    "casual_dating": ["casual"],
    "friendship": ["friend", "friendship"],
    "open_to_marriage": ["marriage", "marry", "married"],
    "still_exploring": ["exploring"],
}


class ConciergeIn(BaseModel):
    query: str = Field(min_length=3, max_length=500)


def _stem(w: str) -> str:
    for suf in ("ing", "s"):
        if w.endswith(suf) and len(w) - len(suf) >= 4:
            w = w[: -len(suf)]
            break
    return w[:-1] if len(w) > 4 and w[-1] == w[-2] else w


def parse_query(text: str, known_interests: set[str]) -> dict:
    t = text.lower()
    out: dict = {"intentions": [], "interests": [], "nearby": False}
    if m := re.search(r"(\d{2})\s*(?:-|–|—|to|and)\s*(\d{2})", t):
        lo, hi = sorted((int(m.group(1)), int(m.group(2))))
        out["age_min"], out["age_max"] = max(18, lo), min(99, hi)
    elif m := re.search(r"(?:in (?:their|her|his) )?(\d)0s", t):
        out["age_min"], out["age_max"] = max(18, int(m.group(1)) * 10), int(m.group(1)) * 10 + 9
    for key, words in INTENT_WORDS.items():
        if any(w in t for w in words):
            out["intentions"].append(key)
    tokens = {_stem(w) for w in re.findall(r"[a-z]+", t)}
    for interest in sorted(known_interests):
        if _stem(interest.lower()) in tokens:
            out["interests"].append(interest)
    out["nearby"] = bool(re.search(r"\b(near|nearby|close|local|around me)\b", t))
    if "verified" in t:
        out["verified_only"] = True
    return out


async def parse_with_llm(text: str) -> dict | None:  # pragma: no cover - needs credentials
    if get_settings().llm_provider == "none":
        return None
    return None  # wire provider SDK here; must return the same dict shape as parse_query


@router.post("/search", dependencies=[Depends(rate_limit("concierge", 30, 60))])
async def search(body: ConciergeIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    plan = await entitlements.plan_for(db, user)
    if plan.limits.get("concierge_per_day", 0) <= 0:
        raise HTTPException(402, "AI Concierge requires VEO Plus or higher")
    remaining = await entitlements.consume(db, user, "concierge_per_day", "concierge")

    pool = await find_candidates(db, user, Filters(), include_swiped=True)
    vocabulary = {i for c in pool for i in (c.profile.interests or [])}
    parsed = (await parse_with_llm(body.query)) or parse_query(body.query, vocabulary)

    f = Filters(age_min=parsed.get("age_min"), age_max=parsed.get("age_max"), intentions=parsed["intentions"],
                verified_only=parsed.get("verified_only", False))
    cands = await find_candidates(db, user, f, include_swiped=False)
    if parsed["interests"]:
        cands = [c for c in cands if set(parsed["interests"]) & set(c.profile.interests or [])]
    note = None
    if parsed["nearby"]:
        mine = await db.get(Location, user.id)
        if mine is None:
            note = "Share your approximate location to filter by nearby."
        else:
            cands = [c for c in cands if c.loc and c.loc.nearby_enabled and
                     nearby.cell_distance_km(nearby.effective_cell(mine), nearby.effective_cell(c.loc)) <= 25]
    me = await db.get(Profile, user.id)
    results = []
    for c in cands:
        comp = matching.compute(me, c.profile)
        card = await serialize(db, user, c)
        reasons = list(comp.reasons)
        if parsed["interests"]:
            hit = sorted(set(parsed["interests"]) & set(c.profile.interests or []))
            reasons.insert(0, "Matches your request: " + ", ".join(hit))
        card["compatibility"] = {"score": comp.score, "reasons": reasons, "signals": comp.signals}
        results.append(card)
    results.sort(key=lambda r: r["compatibility"]["score"], reverse=True)
    await db.commit()
    return {"understood": parsed, "note": note, "requests_remaining": remaining, "results": results[:20]}
