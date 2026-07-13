# Feature Requirements: Quick Spot Mark (in-app one-tap)

> **Update (2026-07-13):** the feature has since outgrown these requirements —
> the button is now a persistent "Mark Spot" FAB rendered by both layouts on
> every signed-in page (web uses browser geolocation via `geolocation#mark`;
> the app keeps the CoreLocation bridge), and the onboarding tour includes a
> step for it. The original scope below is kept for history.

## Goal
Let an angler create a fishing spot at their current GPS location with a **single
tap**, without filling out the full spot form. The spot is created immediately
with a placeholder name and the device's coordinates, so the user can keep
fishing and enrich it later (rename, set visibility, add catches) from their
Spots list.

This is the in-app button version (no hardware-button / Action Button / App
Intent work — that is explicitly out of scope here). The tap target is a
persistent native-feeling button inside the Hotwire Native iOS shell that reuses
the existing `geolocation` bridge to obtain a CoreLocation fix.

## Scope boundaries
- **In scope:** a new server endpoint that creates a spot from lat/long alone; a
  quick-mark button surfaced in the iOS app variant; reuse of the existing
  `bridge--geolocation` component to fetch coordinates; tests.
- **Out of scope:** hardware buttons, App Intents, Siri, widgets, Control Center,
  background execution, push notifications, web-browser version of the button.
- **Web behavior must be unchanged.** This is an app-variant feature.

## Conventions to follow (already established in this codebase)
- Read `.claude/skills/ios/SKILL.md` and `docs/ios_app.md` before starting.
- App requests carry `request.variant = :app` (UA contains "Turbo Native");
  gate the button on `turbo_native_app?`.
- Modal/native flows finish with `refresh_or_respond_with_success` so the native
  screen underneath reloads. This feature is not a modal form, but the create
  action must still respond correctly to the app variant (see Server below).
- Spots are created via `current_user.spots.build(... user_ids: [current_user.id])`
  — mirror `SpotsController#build_spot`.
- The spot form seeds default coords `26.709552148360842 / -82.26318349312675`;
  a quick spot must use **real device coordinates**, never those defaults.
- Bridge components: web side in `app/javascript/controllers/bridge/`, only
  active in-app (`BridgeComponent.shouldLoad`). Reuse `geolocation` — do **not**
  write a new bridge component if the existing one suffices.
- Touching `ios/` requires the separate gate `bin/ios-test` (`bin/verify` does
  not compile Swift). Ruby/JS changes still run through `bin/verify`.

---

## 1. Data model / validation
- No new model. Reuse `Spot`.
- Confirm `Spot` validates presence of `name`, `lat`, `long`. A quick spot must
  satisfy these, so the server supplies the name (see below) — the client sends
  only coordinates.
- New quick spots default to `visibility: 'private_spot'` (safest default; user
  can change later). Do not expose a visibility choice in the quick flow.

## 2. Server: quick-create endpoint
Add a dedicated action rather than overloading `create`, so params stay minimal
and auditable.

**Route** (`config/routes.rb`), nested under spots:
```ruby
resources :spots do
  collection do
    post :quick   # POST /spots/quick
  end
end
```

**Controller** — `SpotsController#quick`:
- `before_action :authenticate_user!` (same as the rest of the controller) and
  include it in `block_suspended_poster`'s guard set (a suspended poster must
  not create quick spots either).
- Permit **only** `:lat` and `:long`. Reject anything else.
- Validate that `lat`/`long` are present and parse as finite floats within valid
  ranges (`-90..90`, `-180..180`). On invalid/missing coords, respond with a
  non-blocking error (see response contract) — do not raise.
- Build the spot:
  ```ruby
  @spot = current_user.spots.build(
    lat: parsed_lat,
    long: parsed_long,
    name: default_quick_name,
    visibility: 'private_spot',
    user_ids: [current_user.id]
  )
  ```
- `default_quick_name`: human, timestamped, and safe for the card's `titleize`
  rendering. Example: `"Quick Spot #{Time.current.strftime('%b %-d, %-l:%M %p')}"`.
  (Confirm titleize doesn't mangle it badly; if it does, prefer a format that
  survives, e.g. words + digits separated by spaces.)
- On save success, respond so the app lands somewhere useful:
  - For the app variant, use the same `refresh_or_respond_with_success spots_path, 'Spot marked.'`
    pattern the other spot actions use, OR redirect to `spot_path(@spot)` if you
    want the user to immediately see/rename it — **pick one and note it in the PR
    description.** Recommended: redirect to the new spot's show page so renaming
    is one step away.
  - Return an appropriate flash (`'Spot marked — tap to rename.'`).
- On save failure, redirect back to `spots_path` with `alert:` and the error
  sentence (mirror the `render :new` error style but as a redirect, since there's
  no quick form to re-render).

**Response contract for the client button:**
- Success: standard Turbo redirect (302) that Hotwire Native follows.
- Failure (bad coords / save error): redirect with a flash `alert`. The button
  should re-enable itself; the user sees the flash on the reloaded page.

## 3. Client: the quick-mark button (app-only)
Add a persistent button visible in the iOS app variant on the **Spots index**
(`app/views/spots/index.html.erb`), and optionally the Feed, but start with Spots
only.

- Guard with `<% if turbo_native_app? %>`.
- Reuse the existing `bridge--geolocation` Stimulus controller. It already has a
  `fill` action (writes coords into form fields) and a `locate`/`redirect` action
  (reloads a URL with `?lat=&lng=`). **Neither fits POST-and-create**, so add a
  small new action to `bridge/geolocation_controller.js` — e.g. `mark` — that:
  1. calls `this.send("request", {}, callback)` to get `{latitude, longitude}`;
  2. on a valid reply, submits a POST to `/spots/quick` with those coords using a
     Rails-CSRF-safe mechanism (build and submit a hidden `<form>`, or use
     `fetch` with the `csrf-token` meta header and let Turbo handle the redirect —
     match whatever pattern the codebase already uses for programmatic POSTs);
  3. on a failure reply (no coords), re-enable the button and show the error
     dialog described in **§3a Failure handling** — do NOT silently no-op.
  - Keep `redirect`/`fill`/`locate` intact — you're **adding** an action, not
    changing existing ones. The existing Vitest suite for this controller must
    still pass. In particular, `locate`/`fill` must keep treating any failure as
    "silently re-enable the button" (the "near me" and form-fill buttons must not
    start throwing Settings prompts).
- The button markup wires `data-controller="bridge--geolocation"`,
  `data-bridge--geolocation-target="button"`, and
  `data-action="click->bridge--geolocation#mark"`. Style it with the existing
  `m3-btn` classes and an `m3_icon` (e.g. `add_location_alt` or `bolt`).
- Because the button POSTs, ensure CSRF works: the app variant still renders the
  csrf meta tag — verify and use it.

> Note: the plain web `geolocation_controller.js` should continue to stand down
> in-app. You are only extending the bridge controller, so no web change needed.

## 3a. Failure handling (no location available)
When the quick-mark flow cannot obtain a location, **show an explicit error and
let the user choose what to do** — never silently fail, and never auto-redirect.
The angler tapped the button on purpose; respect that intent.

### Bridge must distinguish failure reasons
Today `GeolocationComponent.swift` collapses every failure into `finish(with: nil)`,
so the web side can't tell *why* it failed. Change the **native reply shape** to
carry a status so the `mark` action can present the right choice:

- Add a `status` (or `error`) field to the reply message the Swift
  `GeolocationComponent` sends. Suggested values:
  - `"ok"` — coordinates present (existing happy path).
  - `"denied"` — `authorizationStatus` is `.denied` or `.restricted` (per-app
    permission off).
  - `"unavailable"` — device-wide Location Services off, timeout, or
    `didFailWithError` (transient / can't-get-a-fix).
- Map the existing `LocationRequester` outcomes to these:
  - `.denied` / `.restricted` → `"denied"`.
  - `didFailWithError`, or a fix that never arrives → `"unavailable"`.
  - A successful fix → `"ok"` with lat/long.
- **Backwards compatibility:** `locate`/`fill` ignore `status` and only look at
  `latitude`/`longitude` (null → silent re-enable, exactly as today). Only the new
  `mark` action reads `status`. This keeps the shared component safe for its other
  two callers.

### Web `mark` action: present the choice
On any non-`ok` reply, re-enable the button (`setBusy(false)`) and show a small
dialog / prompt with two clear actions plus dismiss. The **wording differs by
status** but both offer the same two escape routes:

- **Two user choices (both statuses):**
  1. **"Enter it manually"** → navigate to the standard New Spot form
     (`new_spot_path`). The full form's MapKit picker and manual lat/long let the
     user record the spot without device location. This is the reliable fallback.
  2. **"Open Settings"** → ask the bridge to open iOS Settings (see below), so the
     user can enable location, then come back and tap the button again.
  3. Dismiss / cancel → do nothing (button already re-enabled).

- **Copy by status:**
  - `"denied"`: e.g. *"Spot2fish can't access your location. Enable location
    access in Settings to mark spots here, or enter the spot manually."*
  - `"unavailable"`: e.g. *"Couldn't get your location — Location Services may be
    off, or there's no signal. Turn on Location Services in Settings, or enter the
    spot manually."*
  (Both surface the same two buttons; only the sentence changes.)

- Implementation of the dialog: use whatever confirm/dialog pattern the codebase
  already has (check for an existing modal/confirm helper before hand-rolling one;
  a plain `window.confirm` is acceptable only if nothing better exists, but a
  two-action + cancel choice is better than a binary confirm). Keep it dependency-
  free and app-styled (`m3-*`).

### Opening iOS Settings
The web side can't open Settings; the shell must. Add a minimal path for the
"Open Settings" choice:
- Simplest: extend `GeolocationComponent` (or add a tiny bridge action) so the web
  side can request `openSettings`, and on the Swift side call
  `UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)`.
- This deep-links to **Spot2fish's** Settings page (where the location toggle
  lives) for the `denied` case. For device-wide Location Services off, iOS routes
  the same URL to the app's settings; that's acceptable — the copy already tells
  them what to enable.
- If adding a bridge action is heavier than you want in this change, an acceptable
  interim is to show the manual-entry choice only and include Settings guidance as
  text — but the preferred deliverable includes the working "Open Settings" button.

### Explicitly NOT doing
- No automatic fallback to the form (user must choose).
- No silent re-enable-with-no-message on `mark` (that's only for `locate`/`fill`).

## 4. Path configuration (if the success response navigates to a new screen)
If `quick` redirects to `spot_path(@spot)` and that presentation differs from
default, update **both**:
- `/configurations/ios_v1.json` (`ConfigurationsController`), and
- `ios/Spot2fish/Spot2fish/Resources/path-configuration.json`.
Keep the two in sync (per `docs/ios_app.md`). If it just refreshes `spots_path`,
no path-config change is needed.

---

## 5. Tests (all required)

**RSpec — request/controller spec** (`spec/requests/` or extend
`spec/controllers/spots_controller_spec.rb`):
- `POST /spots/quick` with valid lat/long creates exactly one spot owned by the
  current user, with `visibility == 'private_spot'`, a non-blank name, and the
  exact coordinates sent (not the form defaults).
- Missing/invalid coords → no spot created, redirect with alert.
- Suspended poster → blocked (no spot created).
- Unauthenticated → redirected to sign in.
- App variant (Turbo Native UA) success response matches the chosen contract
  (`refresh_or_respond_with_success` vs redirect to show) — assert whichever you
  implemented, mirroring `spec/requests/hotwire_native_spec.rb` patterns.

**Vitest — bridge controller** (`spec/javascript/controllers/bridge_geolocation_controller.test.js`):
- Add cases for the new `mark` action:
  - On a `status: "ok"` reply with coords, it POSTs to `/spots/quick` with those
    coords; button shows busy while awaiting the shell.
  - On `status: "denied"`, it does NOT POST, re-enables the button, and surfaces
    the error choice (assert the dialog/prompt is shown and offers manual-entry +
    Settings actions).
  - On `status: "unavailable"`, same as denied but with the unavailable copy.
  - "Enter it manually" navigates to `new_spot_path`; "Open Settings" triggers the
    bridge Settings request (assert `send` is called with the openSettings event,
    or the settings action fires — match your implementation).
- Keep the existing `locate`/`fill`/redirect tests green, and add/keep a test
  proving `locate` still silently re-enables on a null-coords reply (regression
  guard that the shared component's other callers weren't changed).

**XCUITest — full-flow** (`ios/Spot2fish/Spot2fishUITests/`):
- Model it on `GeolocationUITests.swift`: inject a simulated
  `XCUIDevice.shared.location`, log in via dev quick-login, go to the Spots tab,
  tap the quick-mark button, accept the springboard location permission alert if
  it appears, and assert the newly created spot appears (name prefix "Quick Spot"
  or lands on its show page).
- Name any created records with a sweepable prefix if the harness expects it, or
  confirm `bin/ios-test`'s cleanup (`Spot.where("name LIKE 'uitestspot%'")`)
  covers your test data — if your quick spots are named "Quick Spot …", either
  extend the sweep or override the name in the test. **Do not leave orphaned test
  records.**

**Gate commands to run before opening the PR:**
```bash
bin/verify          # Ruby + JS (RSpec, Vitest, rubocop, brakeman)
bin/ios-test --unit # Swift unit tests
bin/ios-test        # full XCUITest suite (boots/seeds a dev server if needed)
```

---

## 6. Acceptance criteria
1. In the iOS app, the Spots screen shows a "Mark Spot" button (app variant only;
   absent on web).
2. Tapping it requests location once; on grant, a private spot is created at the
   real device coordinates with a timestamped placeholder name, and the user is
   taken to a screen where they can rename it (show page or refreshed list).
3. When location is denied or unavailable, the button re-enables and shows an
   explicit error with two choices — "Enter it manually" (→ New Spot form) and
   "Open Settings" (→ iOS Settings) — plus dismiss. No spot is created, and there
   is no automatic redirect. Copy differs for denied vs. unavailable.
4. The "near me" and form-fill uses of the shared geolocation bridge are
   unchanged — they still silently re-enable on failure (no Settings prompt).
5. The created spot is owned by the current user and defaults to private.
6. Web behavior and all existing tests are unchanged; new tests cover server,
   bridge JS, and the iOS flow.
7. Path-config files stay in sync if navigation behavior changed.

## 7. Open decisions to confirm in the PR description
- Success navigation: redirect to the new spot's **show page** (recommended, one
  tap to rename) vs refresh the **Spots list**.
- Placeholder name format (must survive `titleize` rendering on the spot card).
- Whether to also surface the button on the Feed in a later change.
