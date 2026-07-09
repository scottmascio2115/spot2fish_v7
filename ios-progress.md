# Quick Spot Mark — iOS-native pass progress

Source of truth: `docs/features/quick_spot_mark_requirements.md` §3a, §4, §5. Re-read each iteration.
Depends on the merged Ruby/JS half (verified present on branch `feature/quick-spot-mark`): `SpotsController#quick`, `bridge--geolocation#mark`, `_quick_mark_button` partial.

## Task status
- [ ] I1 — `GeolocationComponent.swift` status field ("ok"/"denied"/"unavailable") + Swift unit test  ← IMPLEMENTED, running `bin/ios-test --unit`
- [ ] I2 — `openSettings` bridge path (Swift) + wire JS Open Settings (remove TODO)
- [ ] I3 — path-config (likely NO-OP — see note)
- [ ] I4 — XCUITest full flow + cleanup

## Environment facts
- Xcode 26.5, simulators incl. `iPhone 17` (bin/ios-test default DEVICE) available.
- **Xcode project uses `PBXFileSystemSynchronizedRootGroup`** (8 refs; existing test files are NOT listed in project.pbxproj). New `.swift` files dropped into `Spot2fishTests/` or `Spot2fishUITests/` are auto-included — no pbxproj edit needed.
- `bin/ios-test --unit` = `-only-testing:Spot2fishTests`, no server. Full `bin/ios-test` boots a seeded dev Rails server + simulator, runs with `-retry-tests-on-failure -test-iterations 2`.
- UITest base: `Spot2fishUITestCase` (UITestHelpers.swift) — `loginAsUser()`, `app.tapWeb(label, type:, timeout:)`, `app.webText`/`webExact`, `visibleWebView`, `Self.coldLoad`(30)/`warmLoad`(15). Springboard permission alert handled by querying `com.apple.springboard` directly (see GeolocationUITests).
- **Cleanup sweep** (bin/ios-test:85): `Spot.where("name LIKE 'uitestspot%'").destroy_all`. Quick spots are named "Quick Spot …" server-side → NOT caught. I4 must extend the sweep (spec-permitted) OR rename created record. Card renders names via `titleize` (spaces at case/digit boundaries) — match on the "Quick Spot" prefix.

## I1 implementation
- Introduced file-scope `enum LocationOutcome { ok(lat,long) / denied / unavailable }` and `struct LocationMessage(outcome:)` (internal, so `@testable import Spot2fish` reaches them). Reply still carries `latitude`/`longitude` (nil on non-ok) → back-compat for locate/fill; adds `status`.
- `LocationRequester` now maps: notDetermined→request auth; authorized→fix; denied/restricted→`.denied`; didFailWithError/empty fix→`.unavailable`; added a 15s fix timeout DispatchWorkItem → `.unavailable` so the web button never hangs. `finish` cancels the timeout and one-shots the completion.
- Unit test `GeolocationComponentTests.swift`: ok carries coords+status; denied/unavailable null coords; JSON has status+latitude+longitude keys.

## I3 note (decision)
Success redirects to `spot_path(@spot)` = `/spots/:id` (show page). Path config has NO rule for `/spots/[0-9]+$`, so it uses the DEFAULT push presentation onto the Spots tab nav stack — which is exactly the desired behavior (land on show page, rename one tap away). **No path-config change needed; both files already in sync.** I3 = documented no-op.

## Next: confirm I1 unit gate green → commit → I2
