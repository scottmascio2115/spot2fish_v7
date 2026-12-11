import { defineConfig, devices } from '@playwright/test';

// End-to-end smoke suite. It runs against whatever SMOKE_BASE_URL points at:
//   * a DEPLOYED environment (true production) - the "Production smoke tests"
//     workflow (.github/workflows/smoke.yml), configured from repository secrets;
//   * a locally booted app in the `test` environment - the `e2e` job in
//     .github/workflows/ci.yml, which starts `bin/rails server` on
//     http://127.0.0.1:3000, seeds it (`rake smoke_test:setup` + e2e/ci_seed.rb)
//     and generates throwaway credentials per run (no repository secrets).
// Configure via env / CI secrets:
//   SMOKE_BASE_URL        - the URL to hit (e.g. https://app.example.com)
//   SMOKE_TEST_EMAIL      - dedicated, non-admin smoke account
//   SMOKE_TEST_PASSWORD   - its password
//   SMOKE_TEST_TOKEN      - shared secret for the scoped Turnstile bypass
//                           (see Users::SessionsController#smoke_login_bypass?)
//
// The bypass token is sent as X-Smoke-Test-Token on exactly one request, the
// login POST made by e2e/global-setup.ts, which is the only place the server
// honors it (and only for the configured smoke email). It is not a context-wide
// extra header: that would also hand it to every third-party origin the pages
// load (fonts, map tiles, video embeds).
//
// The suite is read-only: e2e/guard.ts aborts (and fails the test on) any
// non-GET request to the app and anything addressed to Skipper. The one write
// is the smoke account's sign-in in e2e/global-setup.ts; e2e/global-teardown.ts
// deletes the saved session afterwards.
const baseURL = process.env.SMOKE_BASE_URL;

// Anything but an app booted on this machine is treated as a deployed
// environment. There a trace, a screenshot or the HTML report would hold the
// smoke token header, the session cookie or a signed-in page, so none is ever
// written, whatever flags the suite is started with: failures are printed to
// the log by the list reporter and that is all. (The repository is public, and
// so are its workflow artifacts.)
const bootedLocally = /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?\/?$/.test(baseURL ?? '');

export default defineConfig({
  testDir: './e2e',
  globalSetup: './e2e/global-setup.ts',
  timeout: 30_000,
  expect: { timeout: 10_000 },
  retries: 1,
  forbidOnly: !!process.env.CI,
  globalTeardown: './e2e/global-teardown.ts',
  reporter: bootedLocally ? [['list'], ['html', { open: 'never' }]] : [['list']],
  use: {
    baseURL,
    storageState: 'e2e/.auth/user.json',
    trace: bootedLocally ? 'on-first-retry' : 'off',
    screenshot: bootedLocally ? 'only-on-failure' : 'off',
    video: 'off',
  },
  projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'] } }],
});
