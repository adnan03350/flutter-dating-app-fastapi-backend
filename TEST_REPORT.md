# Test report

Run on 2026-10-13, Windows 11, Python 3.10, Flutter 3.44.5, Node 24. Numbers are copied from the actual runs.

| Suite | Command | Result |
|---|---|---|
| Backend, SQLite | `cd backend && python -m pytest -q` | **43 passed, 2 skipped** (skips: pgvector test, PostGIS test — need Postgres) |
| Backend, **PostgreSQL 16 + pgvector** | `TEST_DB=postgres python -m pytest -q` | **44 passed, 1 skipped** (skip: PostGIS — not in the bundled local build) |
| Alembic on PostgreSQL | `alembic upgrade head`, `alembic check`, `alembic downgrade base` | upgrade OK (34 tables), "No new upgrade operations detected", downgrade OK |
| Flutter static analysis | `flutter analyze` | No issues found |
| Flutter tests | `flutter test` | 6 passed (age maths, router/welcome, edit-profile payload defaults, mystery empty/anonymous states, premium never fakes a purchase) |
| Android release APK | `flutter build apk --release` | Built (see below) |
| Android App Bundle | `flutter build appbundle --release` | Built; debug-signed unless `key.properties` exists |
| Admin | `npx tsc --noEmit`, `npm run build` | Pass; login + overview + plans/flags exercised in a browser against the live API |

## What the backend tests prove (not exhaustive)
Age gate boundary (exactly 18 passes, 17 fails) · sensitive identity hidden until consent · mutual-gender filtering · deterministic, explained compatibility · matches/chat authorization (outsider 404) · block cuts everything · like/message-request caps (premium cannot lift the latter) · Nearby opt-in, k-anonymity, no precise coordinates, viewer-independent markers · Travel Mode · private-profile follows · concierge quota and real-data-only results · billing returns 503 and never grants tiers · Elite hidden behind a remote flag · media sniffing, size limit, signed-URL expiry, path traversal guard, moderation gating · selfie privacy and staff review · Mystery anonymity and two-sided reveal · games, date plans, stories/moments visibility · wallet/boost atomic spend · notification preferences · rate limiting (in-process and Redis via fakeredis) · token forgery (HS256 wrong key, `alg: none`) · suspended users cut off · deletion removes rows **and files** · pgvector ordering.

## Not tested / gaps
- **Not run on a physical phone** (an Android emulator was used; see Update 2). Camera/gallery, real GPS, video playback and R8-shrunk behaviour on hardware are unverified.
- **iOS not built** (needs macOS).
- PostGIS only exercised in CI (`backend-postgres` job) — not run locally.
- WebSocket path (messages/typing/read) has no automated test.
- Firebase auth, S3 storage, FCM, store billing, LiveKit: not testable without credentials.
- No load/performance test; no external penetration test. Index choices were reasoned, not profiled with `EXPLAIN` on production-size data.
- Docker/compose and GitHub workflows were written but never executed.


## Update 2 (UI redesign) — results
- `flutter analyze`: no issues. `flutter test`: 58 passed / 6 skipped; with `--dart-define=DEMO_MODE=true`: 60 passed / 4 skipped.
- Layout suite runs auth, settings and every onboarding step at 360×640, 393×852, 412×915 and 800×1280 (keyboard open, 1.2–1.3× text) using Roboto metrics.
- Regression test for the onboarding-loop bug was verified to fail on the old behaviour and pass on the fix.
- Backend: 47 passed (SQLite), 48 passed (PostgreSQL 16 + pgvector).
- Manual emulator session (Android API 35 AVD) documented in DEVELOPMENT_PROGRESS.md. **No physical-device testing was performed.**
