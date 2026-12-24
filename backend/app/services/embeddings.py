"""Content-based profile vectors via feature hashing of *declared* fields (interests, values, intention,
lifestyle). It is a genuine, reproducible representation - not a learned model - used by pgvector for
fast candidate retrieval on PostgreSQL. Final ranking still uses the explainable signals in matching.py."""
import hashlib
import math

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from ..models import Profile
from ..models_v2 import EMBED_DIM, ProfileEmbedding
from .matching import INTENTION_GROUPS


def _h(token: str) -> tuple[int, float]:
    d = hashlib.blake2b(token.encode(), digest_size=8).digest()
    return int.from_bytes(d[:4], "big") % EMBED_DIM, 1.0 if d[4] & 1 else -1.0


def embed(p: Profile) -> list[float]:
    v = [0.0] * EMBED_DIM
    feats: list[tuple[str, float]] = [(f"i:{x}", 1.0) for x in (p.interests or [])]
    feats += [(f"v:{x}", 0.8) for x in (p.personality or {}).get("values", [])]
    feats += [(f"l:{k}={val}", 0.4) for k, val in (p.lifestyle or {}).items()]
    if p.relationship_intention:
        for g in INTENTION_GROUPS.get(p.relationship_intention, {p.relationship_intention}):
            feats.append((f"n:{g}", 1.2))
    for tok, w in feats:
        idx, sign = _h(tok)
        v[idx] += sign * w
    norm = math.sqrt(sum(x * x for x in v)) or 1.0
    return [round(x / norm, 5) for x in v]


async def refresh(db: AsyncSession, profile: Profile) -> None:
    row = await db.get(ProfileEmbedding, profile.user_id)
    vec = embed(profile)
    if row is None:
        db.add(ProfileEmbedding(user_id=profile.user_id, vec=vec))
    else:
        row.vec = vec


async def nearest_ids(db: AsyncSession, user_id: int, limit: int = 300) -> list[int] | None:
    """Top-N most similar profiles by cosine distance. PostgreSQL + pgvector only; None elsewhere."""
    if db.bind.dialect.name != "postgresql":
        return None
    if await db.get(ProfileEmbedding, user_id) is None:
        return None
    rows = await db.execute(text(
        "SELECT user_id FROM profile_embeddings WHERE user_id <> :u "
        "ORDER BY vec <=> (SELECT vec FROM profile_embeddings WHERE user_id = :u) LIMIT :n"), {"u": user_id, "n": limit})
    return [r[0] for r in rows]
