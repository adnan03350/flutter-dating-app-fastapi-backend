
from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.ext.asyncio import AsyncSession

from ..config import get_settings
from ..db import get_db
from ..models import IdentityPreference, Location, User
from ..security import current_user, rate_limit
from ..services import entitlements, nearby
from ..services.candidates import Filters, find_candidates, serialize

router = APIRouter(prefix="/nearby", tags=["nearby"], dependencies=[Depends(rate_limit("nearby", 60, 60))])

# Lifestyle / recent-activity filters are paid ("advanced_nearby_filters").


async def _gather(db, user, age_min, age_max, intentions, interests, max_km, verified_only, recent_hours,
                  genders, view):
    s = get_settings()
    me_loc = await db.get(Location, user.id)
    if not me_loc or not me_loc.nearby_enabled:
        raise HTTPException(403, "Turn on Nearby visibility to see nearby people (it is opt-in and reciprocal)")
    if verified_only or recent_hours or interests:
        await entitlements.require_feature(db, user, "advanced_nearby_filters")
    if not max_km:  # default to the user's own saved distance preference
        ident = await db.get(IdentityPreference, user.id)
        max_km = float(ident.max_distance_km if ident else 50)
    f = Filters(age_min=age_min, age_max=age_max, intentions=intentions or [], interests=interests or [],
                verified_only=verified_only, recently_active_hours=recent_hours, genders=genders or [])
    cands = await find_candidates(db, user, f, include_swiped=True, require_nearby=True)
    mine = nearby.effective_cell(me_loc)
    within = []
    for c in cands:
        km = nearby.cell_distance_km(mine, nearby.effective_cell(c.loc))
        if max_km and km > max_km:
            continue
        within.append((km, c))
    # k-anonymity: refuse to reveal anyone unless enough opted-in users are in the area.
    if len(within) < s.nearby_min_anonymity:
        return [], True
    within.sort(key=lambda t: t[0])
    out = []
    for km, c in within[: s.nearby_max_results]:
        card = await serialize(db, user, c)
        card["distance"] = nearby.distance_bucket(km)
        if view == "map":
            cx, cy = nearby.effective_cell(c.loc)
            lat, lng = nearby.marker_position(c.user.id, cx, cy)
            card["marker"] = {"lat": round(lat, 4), "lng": round(lng, 4)}
        out.append(card)
    return out, False


@router.get("/list")
async def nearby_list(age_min: int | None = Query(None, ge=18), age_max: int | None = Query(None, le=99),
                      intentions: list[str] | None = Query(None), interests: list[str] | None = Query(None),
                      max_km: float | None = Query(None, gt=0), verified_only: bool = False,
                      recently_active_hours: int | None = Query(None, ge=1, le=720),
                      genders: list[str] | None = Query(None),
                      user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    items, withheld = await _gather(db, user, age_min, age_max, intentions, interests, max_km, verified_only,
                                    recently_active_hours, genders, "list")
    return {"items": items, "withheld_for_privacy": withheld}


@router.get("/map")
async def nearby_map(age_min: int | None = Query(None, ge=18), age_max: int | None = Query(None, le=99),
                     intentions: list[str] | None = Query(None), interests: list[str] | None = Query(None),
                     max_km: float | None = Query(None, gt=0), verified_only: bool = False,
                     recently_active_hours: int | None = Query(None, ge=1, le=720),
                     genders: list[str] | None = Query(None),
                     user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    items, withheld = await _gather(db, user, age_min, age_max, intentions, interests, max_km, verified_only,
                                    recently_active_hours, genders, "map")
    me_loc = await db.get(Location, user.id)
    center = nearby.cell_center(*nearby.effective_cell(me_loc))
    return {"center": {"lat": round(center[0], 3), "lng": round(center[1], 3)}, "items": items,
            "withheld_for_privacy": withheld}
