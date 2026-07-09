# Quick Spot Mark — Progress

Source of truth: `docs/features/quick_spot_mark_requirements.md`. Re-read it every iteration.

## Task status
- [ ] T1 — Route + `SpotsController#quick` + request spec  (IMPLEMENTED, awaiting bin/verify green + commit)
- [ ] T2 — `mark` action in `bridge/geolocation_controller.js` + Vitest
- [ ] T3 — app-only quick-mark button partial on Spots index + spec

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
