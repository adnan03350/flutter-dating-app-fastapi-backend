# Security checklist

Legend: ✅ implemented & tested · 🟡 implemented, untested · ⬜ not done

- ✅ 18+ DOB enforced server-side (boundary tested) · ⬜ ID/selfie age assurance
- ✅ Production refuses to boot with `AUTH_MODE=local` or default JWT secret
- ✅ bcrypt password hashing · ✅ login/register rate limits · 🟡 Firebase token verification
- ✅ Object-level authorization on conversations/messages (outsider gets 404, tested)
- ✅ Blocked users: hidden from feed/nearby/profile, chats cut off (tested)
- ✅ Sensitive identity fields (gender, orientation, pronouns) hidden by default; per-field consent (tested)
- ✅ Precise location never stored; grid cells, distance buckets, k-anonymity, viewer-independent markers (tested)
- ✅ Nearby opt-in + off switch; query rate limit
- ✅ Message-request spam caps on all tiers; declined requests cannot be re-sent (tested)
- ✅ Media keys must live under caller's prefix
- ✅ Admin RBAC + audit log (tested) · ✅ verified badge staff-only
- ✅ Data export & hard deletion of personal data (tested)
- ✅ Billing never grants entitlement without store verification
- 🟡 Rate limiter is in-process (use Redis for multi-instance)
- ⬜ Media moderation (NSFW/CSAM scanning), signed URL access, upload size/type validation
- ⬜ WebSocket tests, token revocation/refresh, CORS policy, security headers
- ⬜ Anti-scraping beyond rate limits (device attestation), bot detection
- ⬜ Dependency scanning, secrets scanning in CI, external penetration test
- ⬜ Cross-border data, retention policy, DSAR workflow beyond JSON export
