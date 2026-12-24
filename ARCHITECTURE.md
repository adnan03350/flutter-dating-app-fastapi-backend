# Architecture

```
Flutter app (Riverpod, GoRouter) ──HTTPS/WSS──► FastAPI ──► PostgreSQL 16 (+pgvector, +PostGIS)
Next.js admin (staff only) ──HTTPS──────────────┘    │└──► Redis (rate limits)
                                                      └──► S3-compatible storage (signed URLs)
Firebase Auth (ID tokens) · FCM/APNs · Apple/Google billing · LiveKit — external, credential-gated
```

## Backend (`backend/app`)
| Area | Files | Notes |
|---|---|---|
| Config | `config.py` | Env-driven; production refuses `AUTH_MODE=local` and default secrets |
| Data | `models.py`, `models_v2.py`, `migrations/` | 34 tables; Alembic `0001` verified on PostgreSQL (upgrade, drift check, downgrade) |
| Auth | `security.py`, `routers/auth.py` | Firebase ID-token verification (prod) / local JWT (dev, test); DOB ≥ 18 enforced server-side |
| Discovery | `services/candidates.py`, `matching.py`, `embeddings.py` | Hard filters (mutual gender interest, age, blocks, visibility) then pgvector retrieval then explainable scoring |
| Nearby | `services/nearby.py`, `routers/nearby.py` | Coarse cells only, distance buckets, k-anonymity, viewer-independent jittered markers |
| Social | `routers/social.py`, `chat.py`, `mystery.py`, `experiences.py`, `content.py` | Follows, message requests, chat + WebSocket, Mystery Connections, games, Stories/Moments |
| Money | `routers/billing.py`, `wallet.py`, `services/entitlements.py` | Plan limits are rows in `plan_configs`; Elite gated by `plan_elite` flag; store verification stubs return 503 |
| Media | `routers/media.py`, `services/storage.py` | Content-sniffed uploads, moderation queue, HMAC-signed expiring URLs (local) / presigned (S3) |
| Staff | `routers/admin*.py` | RBAC (moderator/admin) with audit log |

## Key decisions
- **Compatibility is declared-data only.** `matching.compute` sums weighted overlaps (intention, interests, values, lifestyle) and returns the reasons. No randomness, no hidden signals. pgvector only narrows/orders the candidate pool.
- **Identity is three separate things** (gender identities — multi-valued, orientation, interested-in) with per-field visibility defaulting to *hidden*.
- **Privacy by construction**: exact coordinates are never stored; selfies live under a key prefix that the signer refuses for non-staff; deletion removes rows and files.
- **Fail closed on money**: entitlements change only after server-side store verification, which is unimplemented until credentials exist (HTTP 503, never a fake success).
- **Single-instance caveats**: WebSocket hub is in-process (needs Redis pub/sub for >1 API replica).

## Flutter (`app/lib`)
`core/` (theme, API client, widgets) · `features/{auth,onboarding,discover,nearby,chats,moments,mystery,premium,profile}` · `router.dart` (GoRouter + 5-tab shell + onboarding gate). State via Riverpod `FutureProvider`/`Notifier`; every screen has loading, empty and error states.

## Admin (`admin/`)
Next.js (App Router) client app; token kept in `sessionStorage`; panels: overview, users, reports, selfie queue, media moderation, plans & flags, audit log.
