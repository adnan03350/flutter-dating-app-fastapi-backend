"""Tiered entitlements. Limits live in the plan_configs table so they can change without a release."""
from datetime import datetime, timezone

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from ..models import PlanConfig, UsageCounter, User

TIERS = ["free", "plus", "gold", "elite"]

# None == unlimited (fair-use protected elsewhere). Defaults seeded on first boot.
DEFAULT_PLANS = {
    "free": dict(rank=0, enabled=True,
                 limits={"likes_per_day": 25, "concierge_per_day": 0, "boosts_per_month": 0,
                         "message_requests_per_day": 5},
                 features=[]),
    "plus": dict(rank=1, enabled=True,
                 limits={"likes_per_day": 200, "concierge_per_day": 20, "boosts_per_month": 1,
                         "message_requests_per_day": 5},
                 features=["see_likes", "advanced_nearby_filters", "rewind", "travel_mode",
                           "mystery_connections", "incognito", "chemistry_insights"]),
    "gold": dict(rank=2, enabled=True,
                 limits={"likes_per_day": 500, "concierge_per_day": 50, "boosts_per_month": 4,
                         "message_requests_per_day": 5},
                 features=["see_likes", "advanced_nearby_filters", "rewind", "travel_mode",
                           "mystery_connections", "incognito", "chemistry_insights", "priority_likes",
                           "ai_profile_optimization", "premium_love_notes", "priority_discovery",
                           "profile_themes", "profile_insights"]),
    "elite": dict(rank=3, enabled=False,  # disabled until approved; flip remotely
                  limits={"likes_per_day": 1000, "concierge_per_day": 100, "boosts_per_month": 8,
                          "message_requests_per_day": 5},
                  features=["see_likes", "advanced_nearby_filters", "rewind", "travel_mode",
                            "mystery_connections", "incognito", "chemistry_insights", "priority_likes",
                            "ai_profile_optimization", "premium_love_notes", "priority_discovery",
                            "profile_themes", "profile_insights", "elite_discovery_controls"]),
}


async def seed_plans(db: AsyncSession) -> None:
    existing = {p.tier for p in (await db.execute(select(PlanConfig))).scalars()}
    for tier, cfg in DEFAULT_PLANS.items():
        if tier not in existing:
            db.add(PlanConfig(tier=tier, **cfg))
    await db.commit()


def effective_tier(user: User) -> str:
    if user.tier != "free" and user.tier_expires_at:
        exp = user.tier_expires_at
        if exp.tzinfo is None:
            exp = exp.replace(tzinfo=timezone.utc)
        if exp < datetime.now(timezone.utc):
            return "free"
    return user.tier


async def tier_available(db: AsyncSession, cfg: PlanConfig | None) -> bool:
    """A plan is sellable only if enabled in plan_configs AND (for Elite) the remote `plan_elite` flag is on."""
    if cfg is None or not cfg.enabled:
        return False
    if cfg.tier == "elite":
        from ..models import FeatureFlag
        flag = await db.get(FeatureFlag, "plan_elite")
        return bool(flag and flag.enabled)
    return True


async def plan_for(db: AsyncSession, user: User) -> PlanConfig:
    cfg = await db.get(PlanConfig, effective_tier(user))
    if not await tier_available(db, cfg):
        cfg = await db.get(PlanConfig, "free")
    return cfg


async def require_feature(db: AsyncSession, user: User, feature: str) -> None:
    plan = await plan_for(db, user)
    if feature not in plan.features:
        raise HTTPException(402, f"'{feature}' requires a higher plan")


def _period(key: str) -> str:
    d = datetime.now(timezone.utc)
    return d.strftime("%Y-%m") if key.endswith("month") else d.strftime("%Y-%m-%d")


async def consume(db: AsyncSession, user: User, limit_key: str, usage_key: str) -> int:
    """Increment a counter, raising 429 when the plan limit is reached. Returns remaining (-1 unlimited)."""
    plan = await plan_for(db, user)
    limit = plan.limits.get(limit_key)
    if limit is None:
        return -1
    period = _period(limit_key)
    row = (await db.execute(select(UsageCounter).where(
        UsageCounter.user_id == user.id, UsageCounter.key == usage_key, UsageCounter.period == period
    ))).scalar_one_or_none()
    if row is None:
        row = UsageCounter(user_id=user.id, key=usage_key, period=period, count=0)
        db.add(row)
    if row.count >= limit:
        raise HTTPException(429, f"Daily/monthly limit reached for {usage_key} on your plan")
    row.count += 1
    return limit - row.count


DEFAULT_FLAGS = {"plan_elite": False, "mystery_connections": True, "stories": True, "moments": True,
                 "travel_mode": True, "experiences": True}


async def seed_flags(db: AsyncSession) -> None:
    from ..models import FeatureFlag
    have = {f.key for f in (await db.execute(select(FeatureFlag))).scalars()}
    for k, v in DEFAULT_FLAGS.items():
        if k not in have:
            db.add(FeatureFlag(key=k, enabled=v))
    await db.commit()
