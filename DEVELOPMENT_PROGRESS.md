# VEO — Development Progress

Last updated: 2026-10-13 (see *Update 2* below; older sections may be partly superseded). Reports what exists and what was actually run. Evidence is in [TEST_REPORT.md](TEST_REPORT.md).

Legend: ✅ implemented **and** tested · 🟡 implemented, not (fully) verified · 🔒 blocked on credentials/decision · ⬜ not started

## Update 2 — UI/UX redesign, demo data, responsive layout (2026-10-13)

### Completed
- **Responsive foundation** (`app/lib/core/ui.dart`): `VeoPage` (scrolling body + pinned bottom bar, `SafeArea`, keyboard-aware, max-width column on tablets), `VeoButton`, `VeoTextField`, `SelectCard`, `VeoChip`, `StepProgress`, `Skeleton`, `CompatRing`, `DemoBadge`, `VeoNavBar`, `SettingsGroup/Tile/Switch`, `showVeoDialog`. App-wide text scaling is clamped to 0.9–1.3×.
- **Welcome slides** (4, original illustrations, reduced-motion aware) → **Sign-up / Sign-in** rebuilt (inline validation, DOB card, 18+ check, social buttons that say Firebase is not configured).
- **Onboarding**: 8 animated steps (gender + pronouns, orientation, interested-in, intention, personality, interests/values/lifestyle, photos + bio, Chemistry Passport). Sensitive identity is private by default. Draft is saved after every change and restored after restarting the app.
- **Discover**: swipe deck (drag, rotation, stamps, spring-back), Browse grid, interactive Chemistry Orbit (drag to spin, tap to preview), working filter sheet, loading/empty/error states.
- **Full-screen profile details** (photo carousel, verified badge only when `verified`, bio, prompts, interests, lifestyle, Chemistry Passport, weighted compatibility breakdown, follow/like/message/report/block).
- **Nearby**: real mode unchanged (opt-in, k-anonymity, bands); separate **Demo simulation** mode with map markers, list, bands, filters and preview card.
- **Settings** rebuilt with grouped rows.
- **Demo data (development only)**: 40 fictional adult profiles (21–38; women, men, non-binary, transgender; 16 with portraits, 4 with 2 photos) in `app/assets/demo/profiles.json`, generated deterministically by `app/tool/gen_demo_profiles.py`. Enabled only with `--dart-define=DEMO_MODE=true`. Demo people live only in the app, are labelled "DEMO · FICTIONAL", have negative ids, are never verified, and **never call the backend** (like/follow/message/report are blocked with an explanation). Compatibility is a Dart port of the backend algorithm (parity-tested). `tool/strip_demo_assets.sh` removes demo assets from a production build.

### Bugs found by testing and fixed
- On the emulator: finishing onboarding looped back to step 1 (stale cached profile) → fixed, with a regression test that fails on the old behaviour.
- Orbit outer ring ran off-screen and nodes overlapped; details page scrolled under the status bar; headline text was grey; button glow was clipped into a box; Settings ink splashes were hidden (Material vs coloured box).
- Widget tests used the "Ahem" placeholder font (≈1.8× too wide); tests now load Roboto.

### Files (main)
`app/lib/core/{ui,demo,theme,api}.dart`, `features/auth/{welcome,auth_screens}.dart`, `features/onboarding/onboarding.dart`, `features/discover/{discover,deck,visuals}.dart`, `features/nearby/nearby.dart`, `features/profile/{profile_detail,profile}.dart`, `router.dart`, `main.dart`; backend `services/candidates.py` (adds lifestyle/values to cards); tests `app/test/{layout,features,demo,demo_ui,helpers,flutter_test_config}.dart`, `backend/tests/test_matching.py`.

### Tests actually run
| Run | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test` (demo off, default) | **58 passed**, 6 skipped (demo-UI tests) |
| `flutter test --dart-define=DEMO_MODE=true` | **60 passed**, 4 skipped (demo-off-only tests) |
| Layout tests at 360×640, 393×852, 412×915, tablet 800×1280 (+keyboard, +1.2–1.3× text) | pass: welcome, sign-up, sign-in, settings, every onboarding step, details page |
| Backend SQLite / PostgreSQL 16 | 47 passed / 48 passed |
| `flutter build apk --release` (demo on, LAN) | built (59 MB) → `dist/veo-test-demo.apk` |
| `flutter build appbundle --release` (demo assets stripped) | built (57 MB); archive contains no demo files → `dist/veo-release-no-demo.aab` (debug-signed) |
| **Android emulator** (Pixel-class AVD, API 35, 411×914 dp, then 360×640 dp) | Installed and driven by hand: welcome slides, sign-up validation, sign-in with keyboard open, onboarding steps 1/3/4/8, Discover (Swipe/Browse/Orbit), Nearby simulation map, profile details, Profile, Settings. Screens fit; findings above were fixed. |

**Not tested on a physical phone.** The emulator run is not a substitute for real-device testing (camera, GPS, gestures, performance). Not exercised on the emulator: photo upload, selfie, Stories/Moments, chat, filters sheet by touch.

### Remaining blockers / limits
- Demo portraits are the owner-supplied AI sample images cropped to ~158 px, so they look soft; drop higher-resolution AI-generated images into `assets/demo/photos/` and re-run the generator. Demo profiles without a photo use gradient avatars. A second photo on 4 profiles is a tighter crop of the same portrait.
- The reference image calls the app "Veyo"; the app is still named **VEO**. Confirm the final name.
- The map uses OpenStreetMap tiles only for the test build (a licensed `TILE_URL` is required for release).
- Welcome slides use illustrations, not couple photography (no licensed couple imagery is available).
- Still blocked on external credentials: Firebase, S3, store billing, LiveKit, push.
- iOS not built/tested (needs macOS).

## Approved decisions (applied)
- DOB mandatory, 18+ enforced on the backend ✅. Optional selfie verification ✅ (private storage, staff review, never shown to others). ID-document age assurance ⬜ (schema has `kind` column; no provider chosen).
- Plans: Free, Plus, Gold enabled; **Elite hidden behind the `plan_elite` flag** ✅. All limits are DB rows, editable in the admin dashboard ✅. Prices are **not** stored server-side — they come from the stores 🔒.
- Store billing: verification endpoints exist and return **503** until credentials exist; they never grant anything ✅ (tested).

## Feature status
| Feature | Status |
|---|---|
| Email auth, 18+ gate, account export, hard deletion (rows + files) | ✅ |
| Firebase (Apple/Google) sign-in | 🔒 code path written, untested |
| Onboarding (8 steps) · full profile editing (basics, prompts, lifestyle, identity w/ per-field visibility, preferences) | ✅ backend / 🟡 UI (widget-tested, never run on device) |
| Photo & video management: upload, moderation queue, reorder, delete, signed URLs | ✅ backend (local storage) · 🔒 S3 production storage · 🟡 UI |
| Selfie verification | ✅ backend · 🟡 UI |
| Chemistry Passport (basic) + insights (Plus: pool reach; Gold: weekly likes/matches) + rule-based profile coach | ✅ backend · 🟡 UI |
| Orbit + card discovery, explained compatibility | ✅ backend · 🟡 UI |
| Nearby map/list, filters, Travel Mode | ✅ backend · 🟡 UI · map tiles need a licensed `TILE_URL` 🔒 |
| Follows (private requests), message requests, blocks, reports | ✅ backend · 🟡 UI |
| Likes, matches, Super Sparks, Boosts, wallet | ✅ backend · 🟡 UI |
| Chat (REST + WebSocket text, reactions, read, typing) | ✅ REST · 🟡 WebSocket (untested) · image/voice messages in chat UI ⬜ |
| Voice/video calls | 🔒 needs LiveKit/Agora — not started |
| AI Concierge | ✅ rule-based parser over real data · LLM hook is a stub 🔒 |
| Mystery Connections (anonymous clues, mutual interest, two-sided reveal, report/block) | ✅ backend · 🟡 UI |
| Experiences: This or That, Two Truths, bucket list, date planner, love notes | ✅ backend · 🟡 UI. (Virtual Coffee Date, Couple Quiz, Dream Vacation, Chemistry challenges ⬜) |
| Stories (24h) & Moments (likes, comments, report) | ✅ backend · 🟡 UI |
| Notifications: in-app list, read/delete, per-category preferences, device-token registration | ✅ backend · 🟡 UI · 🔒 push delivery (FCM/APNs creds) |
| Premium UI (plans, add-ons, restore/manage) | 🟡 UI; purchases 🔒 |
| Admin dashboard (Next.js): overview, users, reports, selfie queue, media moderation, plans & flags, audit log | ✅ API · 🟡 UI verified in a browser against the live API; content/support-ticket/system-monitoring screens ⬜ |
| Rate limiting (in-process + Redis), security headers, request IDs, Sentry hook | ✅ |
| Localization / RTL | ⬜ |

## Database
- **PostgreSQL 16 + pgvector: full suite passes** (44 tests) ✅. Alembic migration verified: upgrade, no drift, downgrade ✅. Indexes added for hot paths (discoverability, messages, notifications) 🟡 (not profiled on large data).
- **PostGIS: 🔒 not available in the local Postgres build.** Migration enables it when present; a CI test and a custom `infra/postgres` image (PostGIS + pgvector) are provided but unrun. App logic does not depend on PostGIS (coarse grid cells).
- Transactions: each request commits atomically; wallet spend is a single conditional `UPDATE`.

## Mobile builds
- `flutter analyze`: clean · `flutter test`: 6/6 · `flutter build apk --release` ✅ · `flutter build appbundle --release` ✅ (debug-signed until you add `android/key.properties`).
- **Never installed or run on a device/emulator.** R8 shrinking is enabled and unverified at runtime.
- iOS: needs macOS. Info.plist usage strings added; no iOS build attempted.

## Production readiness
Dockerfiles (api, admin, Postgres+PostGIS+pgvector), `docker-compose.yml`, CI (`ci.yml`: lint, SQLite + Postgres tests, migrations, Flutter, admin build, dependency audit, secret scan) and Android release workflow — **written, not executed**.

## Needs from you (blocking items)
1. Firebase project (Auth) · 2. S3-compatible bucket · 3. Apple/Google developer accounts + store products + server credentials · 4. LiveKit or Agora · 5. FCM/APNs keys · 6. Licensed map tile provider · 7. A Mac for iOS · 8. Android upload keystore · 9. Privacy policy / ToS URLs · 10. Decision on ID-based age assurance.

## Honest caveats
- The "approved screenshots" mentioned in the brief were never shared with me; the UI follows the written palette (Midnight Romance + Electric Coral). Send them and I'll align layouts.
- Screens are polished in structure and states, but have not been reviewed visually on a phone.
- Automated media scanning (NSFW/CSAM) is not implemented; moderation is manual.
- Remaining ⬜ items above (calls, push delivery, localization, remaining experiences, admin support/content/monitoring screens, chat media UI) are not done.
