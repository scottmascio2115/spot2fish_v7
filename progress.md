# Quick Spot Mark — Progress

Source of truth: `docs/features/quick_spot_mark_requirements.md`. Re-read it every iteration.

## Task status
- [x] T1 — Route + `SpotsController#quick` + request spec  ✅ bin/verify GREEN, committed (0cd1167)
- [x] T2 — `mark` action in `bridge/geolocation_controller.js` + Vitest  ✅ bin/verify GREEN, committed (aad9c70)
- [x] T3 — app-only quick-mark button partial on Spots index + spec  ✅ bin/verify GREEN (1189 RSpec / 93 Vitest / 0 rubocop / brakeman clean), committing now

## ✅ FEATURE COMPLETE (Ruby/JS half)
All three tasks implemented with no stubs; `bin/verify` passes end-to-end.

### T3 implementation notes
- `app/views/spots/_quick_mark_button.html.erb`: wrapper `div` with `data-controller="bridge--geolocation"` + `-quick-url-value` (`quick_spots_path`) + `-new-spot-url-value` (`new_spot_path`); a `button_tag` with `data-bridge--geolocation-target="button"` + `data-action="click->bridge--geolocation#mark"`, styled `m3-btn m3-btn--tonal` with `m3_icon('add_location_alt')`.
- Rendered in `app/views/spots/index.html.erb` right after the New Spot link, inside the existing `@tab == 'mine' && !current_user.posting_suspended?` block AND wrapped in `<% if turbo_native_app? %>` — so it's app-variant only, My-Spots-tab only, and hidden for suspended posters (belt-and-suspenders with the server guard).
- Specs in `spec/requests/spots_spec.rb`: present with native UA, absent on web UA, absent for suspended poster in-app.

### What remains OUT OF SCOPE (supervised native pass — do NOT do in this loop)
- `ios/.../GeolocationComponent.swift`: add the `status` field ("ok"/"denied"/"unavailable") to the reply, and an `openSettings` action calling `UIApplication.shared.open(openSettingsURLString)`. The JS `openSettings()` already sends the `openSettings` bridge message (currently a no-op in the shell) — see the TODO in `bridge/geolocation_controller.js`.
- `Spot2fishUITests` XCUITest for the full tap-to-create flow. Note: quick spots are named "Quick Spot …", NOT `uitestspot*`, so the harness sweep (`Spot.where("name LIKE 'uitestspot%'")`) will NOT clean them — the UI test must override the name or extend the sweep to avoid orphaned records.
- Path-configuration: no change needed — success redirects to the normal `spot_path` show page (already presented normally).

### Verify gotchas learned (for future loops)
- Run `bin/verify` as ONE foreground call with a long timeout; overlapping background runs orphan competing `rspec` processes and stall the whole thing. `pkill -9 -f bin/rspec` before re-running if in doubt.
- Full `bin/verify` ≈ 11 min (system specs w/ Selenium dominate) + rubocop/brakeman/vitest.

## T2 implementation notes
- Added `mark` action + helpers (`submitQuickMark`, `hiddenInput`, `csrfToken`, `showLocationError`, `buildLocationDialog`, `dialogButton`, `openSettings`) to the SHARED `bridge/geolocation_controller.js`. `locate`/`fill`/`writeCoordinates`/`redirect`/`setBusy` UNCHANGED — their 5 existing Vitest tests still pass (regression guard).
- `mark` reads `message.data.status` ("ok"/"denied"/"unavailable"); locate/fill still only read latitude/longitude (back-compat). On "ok" → build+submit a hidden `<form>` (Turbo intercepts → follows the 302 to the show page; a `fetch` would swallow navigation). Button stays busy through nav (like locate). On failure → `setBusy(false)` + explicit dialog.
- New Stimulus values: `quickUrl` (default `/spots/quick`), `newSpotUrl` (default `/spots/new`).
- Dialog = native `<dialog>` (mirrors lightbox: `showModal()` with `setAttribute("open")` jsdom fallback), m3-styled (`app/assets/stylesheets/components/_location-dialog.scss`, imported in application.scss). Two actions `[data-role=manual]` → `window.location.assign(newSpotUrl)`, `[data-role=settings]` → `openSettings()`, plus `[data-role=cancel]` + backdrop dismiss. Copy differs denied vs unavailable.
- **openSettings native call is a TODO** — `openSettings()` sends a `send("openSettings", {}, ...)` bridge message that the shell currently ignores (Swift side out of scope this loop). Manual-entry choice works fully today without it. See TODO comment in the action.
- **Vitest gotcha:** jsdom 24 has `<dialog>` but NOT `showModal`/`close` — stub both on `HTMLDialogElement.prototype` in beforeEach (copied from lightbox test). Also stub `HTMLFormElement.prototype.requestSubmit` (jsdom would try real navigation) and `window.location` with an `assign` spy.

## T3 notes (next / current)
- Add app-only quick-mark button to `app/views/spots/index.html.erb`, guarded by `<% if turbo_native_app? %>`. Wire `data-controller="bridge--geolocation"` on a wrapper with `data-bridge--geolocation-quick-url-value` / `-new-spot-url-value`, and a button with `data-bridge--geolocation-target="button"` + `data-action="click->bridge--geolocation#mark"`. Use `m3-btn` + `m3_icon` (`add_location_alt` or `bolt`).
- Existing index already has an app-variant `New Spot` link pattern to mirror. The "My Spots" tab + `!current_user.posting_suspended?` gating exists there.
- Add a request/view spec: button present with native UA on `GET /spots`, absent on web UA. Mirror `spec/requests/hotwire_native_spec.rb` UA. Put it in `spec/requests/spots_spec.rb` (or hotwire_native_spec).

**Branch:** feature/quick-spot-mark (branched off main; commit each task here).
**Verify gotcha:** run `bin/verify` in ONE foreground call with a long timeout; multiple overlapping background runs orphan rspec processes and stall. Kill strays with `pkill -9 -f bin/rspec` before re-running.

## Key codebase facts discovered
- `refresh_or_redirect_to` / `turbo_native_app?` come from turbo-rails gem (`Turbo::Native::Navigation`), NOT app code. `refresh_or_respond_with_success(path, notice)` in `application_controller.rb:58` wraps them for modal forms.
- **Decision (a) is fixed:** quick success `redirect_to spot_path(@spot)` (plain 302 the shell follows) — NOT `refresh_or_respond_with_success`. Show page is a normal route, so NO path-configuration change needed.
- `block_suspended_poster` (application_controller.rb:86) redirects HTML to `feed_path` with alert; guard set extended to `%i[create quick]`.
- Suspended-poster test setup: `3.times { create(:report, reportable: create(:post, user: user)) }`.
- Spot enum visibility: `{ private_spot: 0, shared: 1, public_spot: 2 }`. Validates presence of name/lat/long.
- **Placeholder name:** `"Quick Spot #{Time.current.strftime('%b %-d %-l %M %p')}"` → e.g. "Quick Spot Jul 9 2 14 PM". Verified via `bin/rails runner` that titleize keeps it intact (only "PM"→"Pm"). Space-separated letters+digits — survives card titleize. (Decision (b) fixed.)
- **GOTCHA:** flash alert text with an apostrophe (e.g. "wasn't") gets HTML-escaped in the rendered body (`wasn&#39;t`), so `response.body` include-matching on such copy fails. Assert on `flash[:alert]` instead (request specs expose `flash`).
- Native UA for specs: `'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone'` (mirrors hotwire_native_spec.rb).

## T1 implementation
- `config/routes.rb`: `collection { post :quick }` under `resources :spots`.
- `SpotsController#quick`: parses lat/long via `parse_coordinate` (Float() + finite + range, rescue → nil), private default, timestamped name, redirect to show on save / spots_path alert on failure.
- Spec: `spec/requests/spots_spec.rb` — valid create, param-stripping, missing/out-of-range/unparseable coords, suspended block, guest redirect, app-variant 302 redirect to show. 27 examples green locally.

## T2 notes (next)
- Shared component `app/javascript/controllers/bridge/geolocation_controller.js` has actions `locate` (redirects to `?lat=&lng=`) and `fill` (writes form fields); `redirect` is an internal helper. Both must stay unchanged and keep silently re-enabling on null coords.
- `mark` must read a NEW `status` field from the native reply (`"ok"`/`"denied"`/`"unavailable"`); locate/fill ignore status (back-compat). The Swift status field is OUT OF SCOPE (native pass) — leave a TODO for `openSettings`.

## Next task: T2
