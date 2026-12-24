# Apple App Store release checklist

Legend: ✅ done · ⬜ you must do · 🔒 blocked on credentials/decision

**Not built or tested on iOS.** This environment is Windows; `flutter build ios` / simulator runs need macOS + Xcode. Project scaffolding (`app/ios`) exists.

- ⬜ On a Mac: `flutter pub get && cd ios && pod install`, then `flutter build ios --release --dart-define=API_BASE=https://…`; run on a simulator and a physical device.
- ⬜ `ios/Runner/Info.plist` usage strings (currently missing): `NSLocationWhenInUseUsageDescription`, `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSMicrophoneUsageDescription` (voice/calls). The app will crash on camera/photo access without them.
- ⬜ Bundle identifier, team, signing, capabilities: Sign in with Apple, Push Notifications, In-App Purchase.
- 🔒 Sign in with Apple is **mandatory** if Google sign-in is offered (Guideline 4.8) — needs Firebase configured.
- ⬜ Guideline 1.2 (UGC): report ✅, block ✅, moderation ✅, published contact info ⬜, filtering of objectionable content ⬜ (no automated media scanning yet).
- ⬜ Guideline 5.1.1(v): in-app account deletion ✅.
- 🔒 In-App Purchase products + App Store Server API key for receipt verification (endpoint returns 503 until configured). Subscriptions must display price, period and renewal terms, plus Restore Purchases ✅(UI shows notice).
- ⬜ Privacy nutrition labels, privacy policy URL, age rating 17+ (dating/UGC), screenshots (6.7", 6.1", iPad if supported).
- ⬜ App Review notes + a demo account (create a dedicated test user; do not reuse real data).
- ⬜ Replace OSM default tiles with a licensed provider via `TILE_URL`.
