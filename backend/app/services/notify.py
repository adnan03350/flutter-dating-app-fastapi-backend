from sqlalchemy.ext.asyncio import AsyncSession

from ..models import Notification, Profile

KIND_TO_PREF = {
    "message": "messages", "match": "matches", "mystery_match": "mystery", "mystery_invite": "mystery",
    "mystery_revealed": "mystery", "like": "likes", "follow": "follows", "follow_request": "follows",
    "follow_approved": "follows", "message_request": "message_requests", "request_accepted": "message_requests",
}


async def notify(db: AsyncSession, user_id: int, kind: str, **data) -> None:
    """Persist an in-app notification unless the user switched that category off.
    Push delivery (FCM/APNs) is performed by a worker when credentials are configured."""
    pref = KIND_TO_PREF.get(kind)
    prof = await db.get(Profile, user_id)
    if pref and prof is not None and (prof.notification_prefs or {}).get(pref) is False:
        return
    db.add(Notification(user_id=user_id, kind=kind, data=data))
