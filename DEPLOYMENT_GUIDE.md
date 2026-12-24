# Deployment guide

> The Docker/compose files have **not been executed** in the authoring environment (no Docker there). Treat the first deploy as a verification step. The same code *has* been tested against a real PostgreSQL 16 + pgvector (not PostGIS) locally.

## 1. Prerequisites you must supply
Domain + TLS · Firebase project (Auth) · S3-compatible bucket · Sentry DSN (optional) · Apple Developer / Google Play accounts · LiveKit (calls; not built yet) · map tile provider key.

## 2. Configure
```bash
cp backend/.env.example .env      # then set: POSTGRES_PASSWORD, JWT_SECRET, LOCATION_HMAC_SECRET, MEDIA_SECRET,
                                  # FIREBASE_PROJECT_ID, S3_*, ADMIN_ORIGIN, PUBLIC_API_URL, SENTRY_DSN
openssl rand -hex 32              # use for each *_SECRET
```

## 3. Run
```bash
docker compose up -d --build      # db → migrate (alembic upgrade head) → api, admin, redis
python -m scripts.make_admin you@example.com --role admin   # after signing in once from the app (Firebase mode)
```
Put a reverse proxy (Caddy/nginx/ALB) in front for TLS; keep `TRUST_PROXY=true` only when it is yours. Route `/ws` as WebSocket.

## 4. Database
`alembic upgrade head` creates `vector` (required) and `postgis` (when available). Back up with `pg_dump`; the `media` volume only matters for `STORAGE_BACKEND=local` — use S3 in production.

## 5. Mobile builds
```bash
flutter build appbundle --release \
  --dart-define=API_BASE=https://api.yourdomain.com \
  --dart-define=TILE_URL="https://api.maptiler.com/maps/streets-v2-dark/{z}/{x}/{y}.png?key=KEY" \
  --dart-define=TILE_ATTRIBUTION="© MapTiler © OpenStreetMap contributors"
```
Android signing: create an upload keystore, place `android/key.properties` (git-ignored) — otherwise the build is debug-signed and Google Play rejects it. HTTP is blocked in release builds unless `ORG_GRADLE_PROJECT_allowCleartext=true` is set (LAN testing only).
iOS: requires macOS + Xcode; see `APP_STORE_RELEASE_CHECKLIST.md`.

## 6. Observability
Structured access log with request IDs (`X-Request-ID`), no query strings logged. Set `SENTRY_DSN` for error reporting. `GET /health` for load-balancer checks. Add uptime + DB/Redis dashboards in your cloud provider (not included).

## 7. Rollback
`alembic downgrade -1`; redeploy previous image tag. Migrations are reversible (tested on PostgreSQL).
