"""Create or promote a staff account.

    python -m scripts.make_admin you@example.com --role admin [--password ...]

With AUTH_MODE=local a password is required for new accounts (prompted if omitted).
With AUTH_MODE=firebase, sign in once from the app first, then run this to promote the existing user."""
import argparse
import asyncio
import getpass
from datetime import date

from sqlalchemy import select

from app import db as dbmod
from app import models  # noqa: F401
from app.config import get_settings
from app.models import IdentityPreference, Profile, User
from app.security import hash_password


async def main(email: str, role: str, password: str | None) -> None:
    engine = dbmod.engine()
    if engine.dialect.name == "postgresql":
        await dbmod.prepare_postgres(engine)
    if not get_settings().is_production:  # production schema comes from `alembic upgrade head`
        async with engine.begin() as conn:
            await conn.run_sync(dbmod.Base.metadata.create_all)
    async with dbmod.session_factory()() as db:
        user = (await db.execute(select(User).where(User.email == email.lower()))).scalar_one_or_none()
        if user is None:
            if get_settings().auth_mode != "local":
                raise SystemExit("User not found. Sign in from the app first, then re-run to promote them.")
            pw = password or getpass.getpass("Password (min 8 chars): ")
            if len(pw) < 8:
                raise SystemExit("Password too short")
            user = User(email=email.lower(), password_hash=hash_password(pw), date_of_birth=date(1990, 1, 1), role=role)
            db.add(user)
            await db.flush()
            db.add(Profile(user_id=user.id, display_name="Staff"))
            db.add(IdentityPreference(user_id=user.id))
        else:
            user.role = role
        await db.commit()
        print(f"{email} is now {role} (id={user.id})")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("email")
    ap.add_argument("--role", choices=["moderator", "admin"], default="admin")
    ap.add_argument("--password")
    a = ap.parse_args()
    asyncio.run(main(a.email, a.role, a.password))
