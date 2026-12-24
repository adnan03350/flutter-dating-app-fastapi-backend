"""Transparent compatibility signals. No randomness: every point maps to a declared field."""
from dataclasses import dataclass, field

from ..models import IdentityPreference, Profile

INTENTION_GROUPS = {
    "serious_relationship": {"serious_relationship", "long_term_partner", "open_to_marriage"},
    "long_term_partner": {"serious_relationship", "long_term_partner", "open_to_marriage"},
    "open_to_marriage": {"serious_relationship", "long_term_partner", "open_to_marriage"},
    "casual_dating": {"casual_dating", "still_exploring"},
    "friendship": {"friendship", "still_exploring"},
    "still_exploring": {"still_exploring", "casual_dating", "friendship", "serious_relationship"},
}

# (signal, weight) — shown to users with the reasons, so the scoring is auditable.
WEIGHTS = {"intention": 35, "interests": 35, "values": 15, "lifestyle": 15}


@dataclass
class Compat:
    score: int
    reasons: list[str] = field(default_factory=list)
    signals: dict[str, int] = field(default_factory=dict)


def gender_tags(ident: IdentityPreference | None) -> set[str]:
    """Genders a person can be found under for others' 'interested in' filters."""
    if not ident:
        return set()
    tags = set()
    for g in ident.gender_identities or []:
        if g in ("woman", "man", "non_binary"):
            tags.add(g)
        elif g == "transgender":
            pass  # transgender is additive, never a separate exclusive bucket
    if ident.gender_self_described:
        tags.add("non_binary")
    return tags


def mutual_interest(a: IdentityPreference | None, b: IdentityPreference | None) -> bool:
    """Both people's declared 'interested in' must include the other's gender. Unset == open."""

    def wants(viewer: IdentityPreference | None, target: IdentityPreference | None) -> bool:
        if not viewer or not viewer.interested_in or "everyone" in viewer.interested_in:
            return True
        tg = gender_tags(target)
        return not tg or bool(tg & set(viewer.interested_in))

    return wants(a, b) and wants(b, a)


def age_ok(pref: IdentityPreference | None, age: int) -> bool:
    return not pref or pref.age_min <= age <= pref.age_max


def compute(viewer: Profile, other: Profile) -> Compat:
    sig: dict[str, int] = {}
    reasons: list[str] = []

    vi, oi = viewer.relationship_intention, other.relationship_intention
    if vi and oi:
        if vi == oi:
            sig["intention"] = WEIGHTS["intention"]
            reasons.append(f"You both want: {vi.replace('_', ' ')}")
        elif oi in INTENTION_GROUPS.get(vi, set()):
            sig["intention"] = WEIGHTS["intention"] // 2
            reasons.append("Your relationship goals are compatible")

    a, b = set(viewer.interests or []), set(other.interests or [])
    shared = sorted(a & b)
    if shared:
        sig["interests"] = min(WEIGHTS["interests"], int(WEIGHTS["interests"] * len(shared) / max(3, len(a | b) / 2)))
        reasons.append("Shared interests: " + ", ".join(shared[:4]))

    va, vb = set((viewer.personality or {}).get("values", [])), set((other.personality or {}).get("values", []))
    sv = sorted(va & vb)
    if sv:
        sig["values"] = min(WEIGHTS["values"], WEIGHTS["values"] * len(sv) // 2)
        reasons.append("Shared values: " + ", ".join(sv[:3]))

    la, lb = viewer.lifestyle or {}, other.lifestyle or {}
    same = [k for k in la if k in lb and la[k] == lb[k]]
    if same:
        sig["lifestyle"] = min(WEIGHTS["lifestyle"], WEIGHTS["lifestyle"] * len(same) // 3)
        reasons.append("Similar lifestyle: " + ", ".join(same[:3]))

    return Compat(score=min(100, sum(sig.values())), reasons=reasons, signals=sig)
