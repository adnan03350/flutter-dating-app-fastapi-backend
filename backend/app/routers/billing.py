"""Subscriptions. Purchases are only ever granted after SERVER-SIDE store verification.

Apple (App Store Server API) and Google (Play Developer API) verifiers need credentials that are not
configured yet, so /billing/verify answers 503 instead of pretending success."""
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from ..config import get_settings
from ..db import get_db
from ..models import PlanConfig, Purchase, User
from ..security import current_user
from ..services import entitlements

router = APIRouter(prefix="/billing", tags=["billing"])

# Product id -> (tier, duration). Store prices are configured in App Store Connect / Play Console
# and fetched by the client from the store; these ids are the only thing the backend needs.
PRODUCTS = {
    "veo.plus.monthly": ("plus", 30), "veo.plus.6months": ("plus", 182), "veo.plus.yearly": ("plus", 365),
    "veo.gold.monthly": ("gold", 30), "veo.gold.6months": ("gold", 182), "veo.gold.yearly": ("gold", 365),
    "veo.elite.monthly": ("elite", 30), "veo.elite.6months": ("elite", 182), "veo.elite.yearly": ("elite", 365),
}


class VerifyIn(BaseModel):
    store: str  # apple | google
    product_id: str
    receipt: str  # Apple signed transaction JWS / Google purchase token


class NotConfigured(Exception):
    pass


async def verify_with_store(store: str, product_id: str, receipt: str) -> tuple[str, datetime]:
    """Returns (transaction_id, expires_at). Implement with the store server APIs."""
    raise NotConfigured(f"{store} verification credentials are not configured")


@router.get("/plans")
async def plans(db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(PlanConfig).order_by(PlanConfig.rank))).scalars().all()
    return [{"tier": p.tier, "limits": p.limits, "features": p.features,
             "products": [k for k, (t, _) in PRODUCTS.items() if t == p.tier]}
            for p in rows if await entitlements.tier_available(db, p)]


@router.post("/verify")
async def verify(body: VerifyIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    if body.product_id not in PRODUCTS or body.store not in ("apple", "google"):
        raise HTTPException(422, "Unknown product or store")
    tier, _ = PRODUCTS[body.product_id]
    plan = await db.get(PlanConfig, tier)
    if not await entitlements.tier_available(db, plan):
        raise HTTPException(409, "This plan is not currently available")
    try:
        txn, expires = await verify_with_store(body.store, body.product_id, body.receipt)
    except NotConfigured as e:
        raise HTTPException(503, str(e))
    if (await db.execute(select(Purchase).where(Purchase.store == body.store, Purchase.transaction_id == txn))).first():
        raise HTTPException(409, "Transaction already redeemed")
    db.add(Purchase(user_id=user.id, store=body.store, product_id=body.product_id, transaction_id=txn,
                    expires_at=expires))
    user.tier, user.tier_expires_at = tier, expires
    await db.commit()
    return {"tier": tier, "expires_at": expires}


@router.get("/me")
async def my_subscription(user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    plan = await entitlements.plan_for(db, user)
    return {"tier": plan.tier, "expires_at": user.tier_expires_at, "limits": plan.limits, "features": plan.features}


@router.post("/dev-grant/{tier}")
async def dev_grant(tier: str, user: User = Depends(current_user), db: AsyncSession = Depends(get_db)):
    """Local development only — disabled outside development/test. Not a purchase."""
    if get_settings().app_env not in ("development", "test"):
        raise HTTPException(404, "Not found")
    if tier not in entitlements.TIERS:
        raise HTTPException(422, "Unknown tier")
    user.tier, user.tier_expires_at = tier, datetime.now(timezone.utc) + timedelta(days=1)
    await db.commit()
    return {"tier": tier}
