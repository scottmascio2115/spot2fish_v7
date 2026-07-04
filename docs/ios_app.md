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
- Sessions persist until explicit sign-out: the native login form force-sets
  `remember_me`, and Devise's remember cookie (1-year sliding window,
  `config/initializers/devise.rb`) re-authenticates after WKWebView drops the
  session cookie on a cold start. Signing out (More tab) invalidates the
  remember token server-side (`expire_all_remember_me_on_sign_out`).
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
(sucker_punch + apnotic). Fires on: comment on your post, new follower, like
on your content, trip invite. `url` is app-relative; the shell routes it on
notification tap. Dead tokens (BadDeviceToken/Unregistered) are pruned.

Configuration (ENV or `rails credentials:edit` under `apns:`):

| ENV | credentials | value |
| --- | --- | --- |
| `APNS_P8_KEY` | `apns.p8_key` | contents of the `.p8` auth key (Apple Developer → Keys, APNs enabled) |
| `APNS_KEY_ID` | `apns.key_id` | key ID of that `.p8` |
| `APNS_TEAM_ID` | `apns.team_id` | Apple Team ID |
| `APNS_BUNDLE_ID` | `apns.bundle_id` | `com.spot2fish.ios` |
| `APNS_SANDBOX` | — | set truthy when pushing to Debug (Xcode-run) builds |

Without credentials the job no-ops, so the feature is inert until configured.

## Universal links

`/.well-known/apple-app-site-association` (`WellKnownController#aasa`) opens
content links (`/spots/*`, `/posts/*`, `/profiles/*`, `/trips/*`, `/catches/*`,
`/trophies/*`, Devise confirmation/password links) in the app. Set
`APPLE_TEAM_ID` (or `apple.team_id` credentials) in production — the file
serves a `TEAMID` placeholder otherwise. The Xcode project's Associated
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

## TestFlight checklist

1. Apple Developer portal: App ID `com.spot2fish.ios` with Push Notifications
   + Associated Domains; APNs `.p8` key created and configured on Heroku (above).
2. `APPLE_TEAM_ID` set in production so the AASA serves real appIDs (until
   then `/.well-known/apple-app-site-association` serves a `TEAMID`
   placeholder and universal links won't associate).
3. Xcode: select your team under Signing & Capabilities (`DEVELOPMENT_TEAM`
   is deliberately not committed), and flip the `aps-environment` entitlement
   from `development` to `production` — the committed
   `Spot2fish.entitlements` is dev-only, so pushes silently miss TestFlight
   builds until it's flipped.
4. Xcode: bump `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION`, Product →
   Archive → Distribute (App Store Connect).
5. App Store Connect (the app record does not exist yet — the Developer
   account does): create the app (bundle id `com.spot2fish.ios`, name,
   primary category — Sports/Lifestyle, SKU). Then, for first submission:
   - **Screenshots** at the required iPhone sizes (6.9" and 6.5"); capture from
     the simulator running against a seeded server.
   - **App Privacy** questionnaire mirroring `PrivacyInfo.xcprivacy`: precise
     location, photos/videos, email, user content — all *linked to identity,
     not used for tracking*, purpose App Functionality.
   - **Age rating** questionnaire: declare user-generated content (posts,
     comments) and the moderation controls; this lands the rating around
     12+/17+.
   - **Privacy Policy URL** (`/privacy-policy`) and terms/EULA
     (`/terms-and-conditions`) — required fields.
   - **Demo account** in review notes: dev quick-login is **not** in
     production, so provide a real account + password. Note how to trigger
     location ("Find spots near me" on Discover) and camera (composer/catch
     photo).
   - **UGC/account guidelines** are covered in-app: self-serve account deletion
     (5.1.1(v), **More → Account settings → Delete Account**) and user blocking
     (1.2, Block on profile pages — see `Block`), alongside report/auto-hide.
   - If App Review asks about `NSAllowsArbitraryLoadsInWebContent`, the
     justification: it applies only to WKWebView content (standard posture for
     Hotwire/browser-style apps); native URLSession traffic stays ATS-strict.
   - **Export compliance**: standard HTTPS/crypto → typically exempt.
   - Verify Turnstile passes on a TestFlight build early (real reviewer
     sign-in); the fallback plan (signed native token + App Attest) is
     documented in the original plan, not built.
6. Push smoke test needs a real device: like a post from a second account,
   tap the push, land on the post.

## Test coverage

- RSpec: `spec/requests/hotwire_native_spec.rb` (variant layout, config
  endpoint, menu, remember-me, refresh redirects, native login CSRF carve-out,
  frameless native form pages),
  `spec/requests/api/v1/device_tokens_spec.rb`, `spec/requests/well_known_spec.rb`
  (incl. the `APPLE_TEAM_ID` vs `TEAMID`-placeholder appID branch),
  `spec/services/push_notifier_spec.rb`, `spec/jobs/send_push_notification_job_spec.rb`.
- Vitest: `spec/javascript/controllers/bridge_*_controller.test.js`.
- **Swift: `bin/ios-test`** (separate gate — `bin/verify` never compiles Swift):
  - `bin/ios-test --unit` → `Spot2fishTests` (PushTokenManager, image
    downscaling, bundled path-config sanity, AppConfig, and `PushRouter`
    notification-tap deep-link resolution). No server needed.
    CI runs this on PRs that touch `ios/**` (`.github/workflows/ios.yml`,
    macOS runner); the full XCUITest suite stays local-only because it needs
    a seeded dev server.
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
  - Deliberately not automated: UI-driven spot deletion (the edit sheet's
    below-the-fold delete link defeats XCUITest scrolling; the destroy →
    refresh_historical_location behavior is pinned by request specs),
    PHPicker photo selection (out-of-process picker, notoriously flaky),
    map-picker search (needs Apple network services), real APNs delivery
    (unit-covered; verify on a device).
