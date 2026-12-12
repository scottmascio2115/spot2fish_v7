---
name: ios
description: Hotwire Native iOS conventions — bridge components, the :app variant, push, and the Swift test gate. Use when touching ios/, bridge controllers, API v1, push notifications, or anything keyed off the Turbo Native UA.
---

# iOS app (Hotwire Native)

Thin Swift shell in `ios/Spot2fish/` (native tabs: Feed · Discover · Spots · Skipper · More) rendering Rails views in webviews. Full reference: `docs/ios_app.md`.

## The separate test gate

**`bin/verify` never compiles Swift.** Touching `ios/` means:

```bash
bin/ios-test --unit   # Swift unit tests (Spot2fishTests) — no server needed
bin/ios-test          # full XCUITest suite against a live dev server
                      # (reuses a running bin/dev server, else boots + seeds one)
```

- The full suite requires a **development**-mode server (it uses the dev quick-login buttons) and always rebuilds JS/CSS first — bridge controllers live in the bundle the webview loads.
- CI runs the full suite too (`.github/workflows/ios-ui.yml`) when `ios/`, `app/javascript/`, the layouts or the JS/gem lockfiles change; `ios.yml` is the quick unit-only run on any `ios/` change (no label needed).
- UI tests write throwaway `uitestspot*` records to the dev DB; the harness sweeps them.
- Override simulator with `DEVICE=…`, server with `SPOT2FISH_BASE_URL=…`. The harness resolves the simulator to a UDID itself (creates it if missing); never pass xcodebuild a device name in CI.
- Under `--uitest-reset` the app blocks every origin but the Rails server (`UITestNetworkIsolation`): no web fonts, no map tiles, no third-party scripts in UI tests. Do not assert on them; use the `coldLoad`/`warmLoad`/`nativeUI` bounds and `waitForNonExistence`, not ad-hoc short timeouts.

## How Rails detects the app

- UA containing "Turbo Native" → `request.variant = :app` (`ApplicationController#set_app_variant`) → `application.html+app.erb`: no web nav, no onboarding tour, no analytics. CSS hooks off `body.hotwire-native`. Add app-specific view overrides as `*.html+app.erb` variants.
- Screen-presentation rules come from `/configurations/ios_v1.json` (`ConfigurationsController`); a bundled copy lives at `ios/Spot2fish/Spot2fish/Resources/path-configuration.json` as offline fallback — **keep the two in sync** when adding routes/modals.
- `/menu` (`MenuController`) backs the More tab.
- Modal forms (spot/catch/trip/profile new+edit) must finish with `refresh_or_respond_with_success` / `refresh_or_redirect_to` so the native modal dismisses AND the screen underneath reloads; web behavior unchanged.

## Bridge components

Web side in `app/javascript/controllers/bridge/` (`bridge--*` controllers; `BridgeComponent.shouldLoad` means they only activate in-app), Swift side in `ios/Spot2fish/Spot2fish/Bridge/`. Existing: `geolocation`, `map-picker`, `photo-picker`, `push-token`, `session`. Adding one means **both** sides plus registering the component name, a Vitest test (`spec/javascript/controllers/bridge_*_controller.test.js`), and usually a Swift unit test.

Prefer a plain web feature unless the capability genuinely needs native (CoreLocation, MapKit, camera, APNs) — the web controller should stand down in-app when a bridge version takes over (see `geolocation`).

## Push

`PushNotifier` → `SendPushNotificationJob` (apnotic) → `DeviceToken` rows registered via `POST /api/v1/device_tokens` (`app/controllers/api/v1/`). Inert without APNs credentials (`APNS_P8_KEY`/`APNS_KEY_ID`/`APNS_TEAM_ID`/`APNS_BUNDLE_ID`, or `apns.*` credentials); set `APNS_SANDBOX` for Xcode-run builds. Dead tokens are pruned automatically — keep that behavior.

## RSpec coverage lives in

`spec/system/native_app_variant_spec.rb` (the `:app` variant driven in a browser with the shell's user agent), `spec/requests/hotwire_native_spec.rb` (variant layout, config endpoint, menu, native login CSRF carve-out), `spec/requests/api/v1/device_tokens_spec.rb`, `spec/requests/well_known_spec.rb` (universal links / AASA), `spec/services/push_notifier_spec.rb`, `spec/jobs/send_push_notification_job_spec.rb`. Extend these when touching the corresponding surface.
