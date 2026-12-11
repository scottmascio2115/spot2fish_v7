# Quick Spot Mark — iOS-native pass progress

Source of truth: `docs/features/quick_spot_mark_requirements.md` §3a, §4, §5. Re-read each iteration.
Depends on the merged Ruby/JS half (verified present on branch `feature/quick-spot-mark`): `SpotsController#quick`, `bridge--geolocation#mark`, `_quick_mark_button` partial.

## Task status
- [x] I1 — `GeolocationComponent.swift` status field + Swift unit test  ✅ bin/ios-test --unit GREEN, committed (65dd7c2)
- [x] I2 — `openSettings` bridge path (Swift) + JS comment update  ✅ Vitest 11/11 + bin/ios-test --unit GREEN, committing now
- [x] I3 — path-config: NO-OP. Verified `/spots/:id` show page has no rule → default push presentation (desired). `PathConfigurationTests` (bundled fallback) + ConfigurationsController unchanged and in sync. Nothing to change.
- [x] I4 — XCUITest full flow + cleanup  ✅ bin/ios-test GREEN (32 passed / 0 failed / 0 skipped; my `testMarkSpotCreatesSpotFromDeviceLocation` = Passed), committing now

## I4 implementation
- `QuickSpotMarkUITests.swift`: inject `XCUIDevice.shared.location`, `loginAsUser()`, Spots tab, `tapWeb("Mark Spot")`, accept springboard "Allow While Using App" if present, assert `webText("Quick Spot")` appears (lands on the new spot's show page). Modeled on GeolocationUITests.
- Cleanup: extended the bin/ios-test sweep to `Spot.where("name LIKE 'uitestspot%' OR name LIKE 'Quick Spot %'").destroy_all` — quick spots are server-named "Quick Spot <timestamp>", so the uitestspot prefix can't be used. Verified via DB: sweep runs post-suite, leaves no orphans.
- **Env gotcha (recorded):** `bin/ios-test` aborts (`set -e`) if `bin/rails db:seed` fails, and the dev seed is NON-idempotent — on an already-seeded dev DB it raises "Email has already been taken" (fixed emails like admin@spot2fish.com in db/seeds.rb). Did NOT touch server-side seed. Workaround: boot a dev server manually first (`bin/rails server -e development -p 3000`); bin/ios-test then detects the running server and skips db:prepare/db:seed. Dev DB was already fully populated (40 users, 531 spots) so tests had everything they needed.
- **Flakiness observed & tolerated:** AuthAndTabs cold-load failed 2 iterations then passed on retry — the harness's `-retry-tests-on-failure -test-iterations 2` absorbed it. My test passed first try.

## I2 implementation
- `GeolocationComponent.onReceive` now switches on `message.event`: `"request"` → `handleRequest()`, `"openSettings"` → `openSettings()` (calls `UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)`). Added `import UIKit`.
- JS: the `openSettings()` action already sent the `openSettings` bridge message and the dialog's "Open Settings" button was already wired to it (from the Ruby/JS pass) — so the only JS edit was replacing the TODO comment with a note that the Swift side now handles it. Vitest openSettings case still green.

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

## ✅ iOS-native pass COMPLETE

All four tasks implemented, no stubs, each committed:
- I1 `65dd7c2` — status field in GeolocationComponent reply + Swift unit tests.
- I2 `bbb0bfd` — openSettings bridge path (Swift) + JS comment update.
- I3 `8f46861` — path-config no-op (documented; /spots/:id uses default push).
- I4 `b4d9b9c` — QuickSpotMarkUITests full flow + extended cleanup sweep.

**All three gates green:**
- `bin/verify` → RSpec 1189/0, rubocop 0 offenses, brakeman clean, Vitest 93/93. (Re-run after the I2 JS comment edit; still green.)
- `bin/ios-test --unit` → passed (incl. GeolocationComponentTests).
- `bin/ios-test` → 32 passed / 0 failed / 0 skipped; `QuickSpotMarkUITests.testMarkSpotCreatesSpotFromDeviceLocation` = Passed. locate/fill callers unchanged and green (GeolocationUITests "near me" still passes).

**Standing note for whoever runs bin/ios-test next:** the dev seed is non-idempotent and `bin/ios-test` aborts on `db:seed` failure. If your dev DB is already seeded, boot a dev server yourself first (`bin/rails server -e development -p 3000`) so the harness reuses it and skips the seed. (I stopped the one I booted after the run.)
