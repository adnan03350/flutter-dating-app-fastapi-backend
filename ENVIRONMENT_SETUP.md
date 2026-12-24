# Environment setup & external services

## Run locally (no external accounts needed)

```bash
cd backend
pip install -r requirements.txt
cp .env.example .env
python -m pytest            # 16 tests
uvicorn app.main:app --reload   # http://localhost:8000/docs
```

```bash
cd app
flutter pub get
flutter run --dart-define=API_BASE=http://10.0.2.2:8000   # Android emulator → host
flutter test
```

Production: `APP_ENV=production`, `AUTH_MODE=firebase`, strong `JWT_SECRET`, `DATABASE_URL=postgresql+asyncpg://…`, then `alembic upgrade head`.

## Integrations (none are configured; no credentials are invented)

| Provider | Purpose | Credentials | Free tier | Alternatives | Status |
|---|---|---|---|---|---|
| Firebase Auth | Apple / Google / email sign-in | `FIREBASE_PROJECT_ID`, iOS/Android config files | Generous (phone auth is paid) | Supabase Auth, Auth0 | Server verify path written, untested |
| PostgreSQL (+PostGIS, pgvector) | Primary DB | `DATABASE_URL` | Neon/Supabase free tiers | RDS, Cloud SQL | Schema/migration ready; untested on PG |
| Redis | Rate limits, WS fan-out | `REDIS_URL` | Upstash free | Memcached (no pub/sub) | Not wired |
| S3-compatible storage | Photos/video/voice | `S3_*` | R2 10 GB free | S3, Backblaze B2 | Endpoint returns 503 |
| LiveKit / Agora | Voice & video calls | `LIVEKIT_*` | LiveKit Cloud free tier | Agora, Daily | Not started |
| FCM / APNs | Push | `FCM_SERVICE_ACCOUNT_JSON`, APNs key | Free | OneSignal | In-app notifications only |
| Apple StoreKit / Google Play Billing | Subscriptions | App Store Connect API key, Play service account; products `veo.{plus,gold,elite}.{monthly,6months,yearly}` | Developer fees: $99/yr Apple, $25 once Google; 15–30% commission | RevenueCat | `/billing/verify` → 503 |
| LLM (Anthropic) | Optional Concierge parsing | `ANTHROPIC_API_KEY` | None | Any provider | Hook stub |
| Map tiles | Nearby map | none (OSM demo tiles) | OSM tile policy forbids heavy production use | MapTiler, Stadia, Mapbox | **Switch before launch** |

## Business decisions still needed
- Legal entity, privacy policy/ToS URLs, age-assurance level (self-declared DOB vs ID/selfie check), and regional compliance (GDPR, state laws).
- Final store prices (set in App Store Connect / Play Console, not in code).
- Whether to enable Elite.

## Demo mode (development only)
`flutter run --dart-define=DEMO_MODE=true` (or build with it) mixes 40 clearly labelled fictional profiles into Discover and adds a "Demo simulation" to Nearby. It is **off by default**. For store builds also run `app/tool/strip_demo_assets.sh` so the fictional data and portraits are not in the binary. Demo profiles never touch the backend or database.
