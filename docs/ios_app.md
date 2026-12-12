# Spot2Fish iOS app (Hotwire Native)

The iOS app is a thin Swift shell (`ios/Spot2fish/`, [hotwire-native-ios](https://github.com/hotwired/hotwire-native-ios) 1.2.x)
with a native tab bar (Feed · Discover · Spots · Skipper · More) rendering the
Rails app's views in webviews. Native bridge components handle what the web
can't: CoreLocation, a MapKit spot picker, camera/photo-library uploads, and
APNs push registration.

## How the Rails side detects the app

- Requests whose User-Agent contains "Turbo Native" get `request.variant = :app`
  (`ApplicationController#set_app_variant`), which renders
  `app/views/layouts/application.html+app.erb` — no web nav bar, no onboarding
  tour, no analytics. CSS hooks hang off `body.hotwire-native`.
- The shell fetches screen-presentation rules from
  `/configurations/ios_v1.json` (`ConfigurationsController`); a bundled copy in
  `ios/Spot2fish/Spot2fish/Resources/path-configuration.json` is the offline
  fallback. Keep the two in sync.
- `/menu` (`MenuController`) backs the More tab.
- The public spots map (`/fishing-spots/map`, Leaflet in the webview) is
  reached from the Spots tab's "Public Spots" segment; its path-configuration
  rule disables pull-to-refresh so dragging the map doesn't trigger a reload.
- Sessions persist until explicit sign-out: the native login form force-sets
  `remember_me`, and Devise's remember cookie (1-year sliding window,
  `config/initializers/devise.rb`) re-authenticates after WKWebView drops the
  session cookie on a cold start. Signing out (More tab) invalidates the
  remember token server-side (`expire_all_remember_me_on_sign_out`).
- CSRF in the app: the shell loads its tabs in parallel, and while there is
  no session cookie (signed out, or any cold start) each request starts its
  own session with its own CSRF token; only the last Set-Cookie survives, so
  forms on the other tabs carry a token the session never issued. Two
  defences: the signed-out account forms (sign in, sign up, forgot password,
  resend confirmation) skip CSRF for native requests (`NativeFormCsrf`), and
  `ApplicationController#verified_request?` accepts any native request whose
  `Origin` is our own origin or whose `Sec-Fetch-Site` is `same-origin`.
  Specs: `spec/requests/native_account_recovery_spec.rb`,
  `spec/requests/native_stale_csrf_spec.rb`, and
  `spec/routing/native_csrf_sweep_spec.rb`, which sends every state-changing
  route as the app with a stale token (forgery protection on) and fails for
  any new route that would refuse it.
- Modal forms (spot/catch/trip/profile new+edit) finish with
  `refresh_or_respond_with_success` / `refresh_or_redirect_to` so the native
  modal dismisses AND the screen underneath reloads (shows the new record);
  web behavior is unchanged.

## Bridge components

Web side in `app/javascript/controllers/bridge/` (they only load inside the
app — `BridgeComponent.shouldLoad` checks the UA for
`bridge-components: [...]`); Swift side in `ios/Spot2fish/Spot2fish/Bridge/`.

| Component | Web controller | What it does |
| --- | --- | --- |
| `geolocation` | `bridge--geolocation` | Discover / Public Spots "near me" via CoreLocation (web controller stands down in-app) |
| `map-picker` | `bridge--map-picker` | Spot form "Pick location on map" → MapKit + search, fills `spot[lat]`/`spot[long]` |
| `photo-picker` | `bridge--photo-picker` | Catch/post/avatar photo buttons → camera or PHPicker, re-encoded to ≤2048px JPEG, injected into the existing file input |
| `push-token` | `bridge--push-token` | On the app layout when signed in: asks for the APNs token and POSTs it to `/api/v1/device_tokens` |

## Push notifications

`PushNotifier.notify(user, title:, body:, url:)` → `SendPushNotificationJob`
(Active Job + apnotic). Fires on: comment on your post, new follower, like
on your content, trip invite. `url` is app-relative; the shell routes it on
notification tap. Dead tokens (BadDeviceToken/Unregistered) are pruned.

It needs APNs credentials (an Apple `.p8` auth key and its IDs) from the
environment or Rails credentials. Without credentials the job no-ops, so the feature is inert until configured.

## Universal links

`/.well-known/apple-app-site-association` (`WellKnownController#aasa`) opens
content links (`/spots/*`, `/posts/*`, `/profiles/*`, `/trips/*`, `/catches/*`,
`/trophies/*`, Devise confirmation/password links) in the app. Until
the Apple team ID is configured, the file serves a `TEAMID` placeholder. The Xcode project's Associated
Domains entitlement lists `applinks:www.spot2fish.com` + apex.

## Native chrome & offline UX

The `:app` variant hides the web nav, so the native tab bar and navigation bar
carry the brand. `Appearance.configure()` (called at launch) gives both opaque
backgrounds with matching `scrollEdgeAppearance` (so they stay solid as content
scrolls under them on iOS 16+) tinted with `AccentColor`. On a failed visit
(offline/timeout — App Review tests airplane mode) `AppNavigatorDelegate`
reuses Hotwire's built-in full-screen error+Retry view but rewrites the network
cases into friendlier copy ("You're offline. Check your connection and tap
Retry.").

## Building & running the app

```bash
open ios/Spot2fish/Spot2fish.xcodeproj    # or:
xcodebuild -project ios/Spot2fish/Spot2fish.xcodeproj -scheme Spot2fish \
  -destination 'platform=iOS Simulator,name=iPhone 17' build
```

- **Simulator**: run `bin/dev` first; Debug builds point at
  `http://localhost:3000` (Turnstile fails open without keys, and the dev
  quick-login buttons work).
- **Physical device**: the phone can't reach `localhost`. Set the
  `SPOT2FISH_BASE_URL` scheme environment variable to `http://<your-lan-ip>:3000`
  (add that IP to `config.hosts` in `config/environments/development.rb`) or a
  tunnel URL. Signing: select your team in Xcode → Signing & Capabilities.
- **Release** builds point at `https://www.spot2fish.com` (`AppConfig.swift`).

### Dependency: hotwire-native-ios is capped below 1.3

The Swift package requirement in `project.pbxproj` is `upToNextMinorVersion`
from 1.2.2, so only 1.2.x patch releases resolve. Upstream 1.3.0/1.3.1 changed
the error API despite the minor version number (`TurboError` is gone and
`HotwireNativeError` replaces it), and `Navigation/AppNavigatorDelegate.swift`
does not compile against them. The cap keeps "Update to Latest Package
Versions" in Xcode, or a regenerated `Package.resolved`, from breaking the
build.

Moving to 1.3 requires:

1. Porting the `FriendlyLoadError` / `visitableDidFailRequest` handling in
   `AppNavigatorDelegate` to `HotwireNativeError`, then raising the requirement.
2. Running the full `bin/ios-test` UI suite, not just `--unit`.
3. Manually checking the offline/Retry screen in airplane mode (see "Native
   chrome & offline UX"); no automated test covers it.

## Test coverage

- RSpec: `spec/requests/hotwire_native_spec.rb` (variant layout, config
  endpoint, menu, remember-me, refresh redirects, native login CSRF carve-out,
  frameless native form pages),
  `spec/requests/api/v1/device_tokens_spec.rb`, `spec/requests/well_known_spec.rb`
  (incl. the configured team ID vs `TEAMID`-placeholder appID branch),
  `spec/services/push_notifier_spec.rb`, `spec/jobs/send_push_notification_job_spec.rb`.
- RSpec system: `spec/system/native_app_variant_spec.rb` drives the `:app`
  variant in headless Chrome with the shell's user agent (native sign-in and
  sign-out, Turbo visits between screens, likes/comments in card frames, the
  frameless New Spot form through to its `refresh_historical_location`
  redirect, Skipper). It runs the same JS bundle the webview loads, but with
  Turbo's browser adapter: the Swift adapter and native bridge are not in play.
- Vitest: `spec/javascript/controllers/bridge_*_controller.test.js`, and
  `spec/javascript/turbo_runtime.test.js`, which checks the bundled Turbo
  still exposes every member the shell's injected adapter script calls
  (hotwire-native-ios 1.2.x `turbo.js`). Update that list when the Swift
  package moves.
- **Swift: `bin/ios-test`** (separate gate — `bin/verify` never compiles Swift):
  - `bin/ios-test --unit` → `Spot2fishTests` (PushTokenManager, image
    downscaling, bundled path-config sanity, AppConfig, and `PushRouter`
    notification-tap deep-link resolution). No server needed.
    CI runs this on every PR that touches `ios/**`
    (`.github/workflows/ios.yml`, macOS runner).
  - `bin/ios-test` → full integration: `Spot2fishUITests` launches the real
    app in the simulator against a live development server (reuses a running
    one, else boots + seeds one and kills it on exit). Covers: signed-out
    launch + tabs, dev quick-login + tab sweep, composer photo → native
    source sheet, Discover near-me through the CoreLocation bridge (simulated
    location + permission alert), and the full create-spot flow through the
    native MapKit picker (modal → save → refresh shows the spot). Tests start
    signed out via the Debug-only `--uitest-reset` launch argument (ephemeral
    WKWebsiteDataStore, so runs are isolated and the developer's simulator
    session is untouched) and write only throwaway `uitestspot*` records to
    the dev DB, which the harness sweeps after the run.
    CI runs the whole of `bin/ios-test` (`.github/workflows/ios-ui.yml`) on a
    macOS runner, against a development server it boots and seeds there,
    whenever the shell or the web files the webview loads change
    (`app/javascript/**`, the layouts, `package.json`/`yarn.lock`,
    `Gemfile.lock`). It is the check that covers a Turbo or bridge upgrade
    inside the real WKWebView.
  - What keeps the gate deterministic (each one answers a CI failure):
    - The simulator is resolved at run time, never assumed. `bin/ios-test`
      waits for the simulator runtime, picks the `DEVICE` (default iPhone 17)
      by UDID, creates it if the machine has none, falls back to any available
      iPhone, boots it and passes `id=<UDID>` to xcodebuild. A device *name*
      makes xcodebuild give up after 60 s on a runner whose CoreSimulator is
      still cold.
    - The app under test talks to the Rails server and nothing else. The
      layouts used to link a render- and script-blocking stylesheet from a
      third-party font host, so a simulator that could not finish an HTTPS
      handshake (seen in CI: its trust daemon stopped answering) never ran the
      JS bundle, Turbo never booted and every tab sat on the native spinner.
      The fonts are now self-hosted (`app/assets/fonts`) and no layout waits
      on another origin (`e2e/gates/third_party.spec.ts` proves it with every
      third-party host unreachable). The isolation stays as a second line:
      with `--uitest-reset` the app installs a WebKit content rule list
      (`UITestNetworkIsolation`, Debug only) that refuses every other origin
      at once, so the suite runs without map tiles and asserts on none.
    - The server counts as ready only once the sign-in page renders both
      quick-login buttons, and the harness requests everything a launch needs
      (path configuration, tab roots, stylesheet, script) before the first test.
    - Waits are upper bounds sized for a hosted runner, and return as soon as
      the element appears: `setUp` waits up to `launchLoad` (300 s) for the
      first rendered page, so launch cost never eats a test's own waits
      (`coldLoad` 120 s, `warmLoad` 60 s, `nativeUI` 30 s); "it is gone"
      checks use `waitForNonExistence` instead of a short fixed pause.
    - Both workflows have `workflow_dispatch`, so a change to the gate can be
      run on its branch the way a push to main would run it.
  - Deliberately not automated: UI-driven spot deletion (the edit sheet's
    below-the-fold delete link defeats XCUITest scrolling; the destroy →
    refresh_historical_location behavior is pinned by request specs),
    PHPicker photo selection (out-of-process picker, notoriously flaky),
    map-picker search (needs Apple network services), real APNs delivery
    (unit-covered; verify on a device).
