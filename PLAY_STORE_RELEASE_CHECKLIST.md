# Google Play release checklist

Legend: ✅ done · ⬜ you must do · 🔒 blocked on credentials/decision

- ✅ `appbundle --release` builds (R8 minify + resource shrinking on). ⬜ **Run it on a real device first** — shrinking can break plugins and was not exercised on a device.
- ⬜ Upload keystore + `android/key.properties` (Play rejects debug-signed bundles). Enrol in Play App Signing.
- ⬜ Change `applicationId` from `com.veo.veo_app` if you want a different package name (permanent once published).
- ⬜ App icon, adaptive icon, feature graphic, screenshots (phone + 7"/10" tablet if offered).
- ⬜ Privacy policy URL, support email, Terms of Service.
- ⬜ **Data safety form**: collects email, DOB, approximate location, photos/videos, messages, purchase history; data encrypted in transit; deletion available in-app (Settings → Delete account) — also provide a web deletion URL.
- ⬜ Content rating questionnaire (user-generated content, dating, 18+ audience). Declare as a dating app; target audience 18+.
- ⬜ UGC policy compliance: in-app report/block ✅, moderation queue ✅, contact for abuse ⬜.
- ⬜ Permissions justification: coarse location (Nearby), camera (photos/selfie verification), internet.
- 🔒 Play Billing products (`veo.plus.*`, `veo.gold.*`, consumables) + service account for server verification — verification endpoint currently returns 503.
- 🔒 FCM server credentials for push; Firebase `google-services.json` for Auth.
- ⬜ Closed testing track with ≥ 12 testers for 14 days (required for new personal developer accounts).
- ⬜ Production API over HTTPS only (`allowCleartext` must stay off).
