"""Privacy-preserving nearby helpers.

* Precise coordinates are snapped to a grid cell immediately and never persisted.
* Distance is returned only as a coarse bucket derived from cell distance.
* Map markers are the target's cell centre plus a jitter that is stable per (target, day) and
  independent of the viewer, so moving around cannot be used to trilaterate someone.
* Results are withheld unless at least k opted-in users share the viewer's neighbourhood.
"""
import hashlib
import hmac
import math
from datetime import datetime, timezone

from ..config import get_settings


def to_cell(lat: float, lng: float) -> tuple[int, int]:
    d = get_settings().nearby_cell_deg
    return math.floor(lat / d), math.floor(lng / d)


def cell_center(cx: int, cy: int) -> tuple[float, float]:
    d = get_settings().nearby_cell_deg
    return (cx + 0.5) * d, (cy + 0.5) * d


def cell_distance_km(a: tuple[int, int], b: tuple[int, int]) -> float:
    d = get_settings().nearby_cell_deg
    lat = (a[0] + 0.5) * d
    dy = (a[0] - b[0]) * d * 111.0
    dx = (a[1] - b[1]) * d * 111.0 * math.cos(math.radians(lat))
    return math.hypot(dx, dy)


def distance_bucket(km: float) -> str:
    if km < 2.5:
        return "< 3 km"
    for edge in (5, 10, 25, 50, 100):
        if km < edge:
            return f"< {edge} km"
    return "> 100 km"


def bucket_upper_km(label: str) -> float:
    return 1e9 if label.startswith(">") else float(label.split()[1])


def marker_position(target_id: int, cx: int, cy: int) -> tuple[float, float]:
    """Stable-per-day jittered marker within the cell. Does not depend on the viewer."""
    day = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    h = hmac.new(get_settings().location_hmac_secret.encode(), f"{target_id}:{day}".encode(), hashlib.sha256).digest()
    u, v = int.from_bytes(h[:4], "big") / 2**32, int.from_bytes(h[4:8], "big") / 2**32
    d = get_settings().nearby_cell_deg
    return (cx + 0.1 + 0.8 * u) * d, (cy + 0.1 + 0.8 * v) * d


def effective_cell(loc) -> tuple[int, int]:
    """Travel Mode: when active, the user is discoverable (and searches) from the chosen coarse cell."""
    if loc.travel_x is not None and loc.travel_y is not None:
        return loc.travel_x, loc.travel_y
    return loc.cell_x, loc.cell_y
