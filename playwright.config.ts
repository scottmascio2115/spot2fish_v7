import { defineConfig, devices } from '@playwright/test';

// End-to-end smoke suite. It runs against whatever SMOKE_BASE_URL points at:
//   * a DEPLOYED environment (true production) - the "Production smoke tests"
//     workflow (.github/workflows/smoke.yml), configured from repository secrets;
//   * a locally booted app in the `test` environment - the `e2e` job in
//     .github/workflows/ci.yml, which starts Puma on
//     http://127.0.0.1:3000, seeds it (`rake smoke_test:setup` + e2e/ci_seed.rb)
//     and generates throwaway credentials per run (no repository secrets).
// Configure via env / CI secrets:
//   SMOKE_BASE_URL        - the URL to hit (e.g. https://app.example.com)
//   SMOKE_TEST_EMAIL      - dedicated, non-admin smoke account
//   SMOKE_TEST_PASSWORD   - its password
//   SMOKE_TEST_TOKEN      - shared secret for the scoped Turnstile bypass
//                           (see Users::SessionsController#smoke_login_bypass?)
//
// The bypass token is sent as X-Smoke-Test-Token on the sign-in and sign-up
// POSTs of the tests that ask for it, the only requests on which the server
// honors it (and only for a smoke address), plus the two token-authenticated
// hooks called from Node (e2e/support/smoke.ts). It is not a context-wide
// extra header: that would also hand it to every third-party origin the pages
// load (fonts, map tiles, video embeds).
//
// What the suite may send is enforced by e2e/guard.ts: any non-GET request to
// the app, and anything addressed to Skipper, is aborted and fails the test
// unless that test declared it. The declared writes are: the smoke account's
// sign-in (e2e/auth.setup.ts), one sign-out, and the sign-up check, which
// creates one throwaway account on an address that cannot receive mail and
// deletes it again. e2e/global-teardown.ts deletes the saved session.
const baseURL = process.env.SMOKE_BASE_URL;

// Anything but an app booted on this machine is treated as a deployed
// environment. There a trace, a screenshot or the HTML report would hold the
// smoke token header, the session cookie or a signed-in page, so none is ever
// written, whatever flags the suite is started with: failures are printed to
// the log by the list reporter and that is all. (The repository is public, and
// so are its workflow artifacts.)
const bootedLocally = /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?\/?$/.test(baseURL ?? '');

// The journey suite (e2e/journeys.spec.ts) signs up, posts, uploads, blocks and
// deletes, so it only ever runs against the app the CI `e2e` job boots for it
// (E2E_JOURNEYS=1, set there and nowhere else). Without the variable the spec
// is not even collected: the production smoke run never walks the journeys.
const journeys = process.env.E2E_JOURNEYS === '1';
const journeyUse = {
  // Each journey signs its own anglers in; none of them is the smoke account.
  storageState: { cookies: [], origins: [] },
  extraHTTPHeaders: {},
};

export default defineConfig({
  testDir: './e2e',
  globalSetup: './e2e/global-setup.ts',
  timeout: 30_000,
  expect: { timeout: 10_000 },
  // No retries against the app booted on the runner (the CI `e2e` job): there a
  // failure is a failure, and a test that only passes the second time is a bug
  // to fix (docs/test_reliability.md).
  // retry-ok: the scheduled smoke run crosses the public internet to a deployed
  // app, where one dropped connection is not a finding; it keeps one retry, and
  // e2e/support/retry-reporter.ts reports every test that needed it.
  retries: bootedLocally ? 0 : 1,
  forbidOnly: !!process.env.CI,
  // The journeys are independent of each other (own anglers, own client
  // address), so the CI runner's four cores can each walk one.
  workers: process.env.CI && journeys ? 4 : undefined,
  globalTeardown: './e2e/global-teardown.ts',
  // The retry reporter says so whenever a test passed only on a retry (it
  // writes test names only, so it is safe on a deployed run too).
  reporter: bootedLocally
    ? [['list'], ['html', { open: 'never' }], ['./e2e/support/retry-reporter.ts']]
    : [['list'], ['./e2e/support/retry-reporter.ts']],
  use: {
    baseURL,
    storageState: 'e2e/.auth/user.json',
    // With no retries there is no "first retry" to trace: keep the trace of any
    // test that fails, or a failure that does not repeat cannot be explained.
    // (The credentials in it are generated per run for an app that no longer
    // exists when the artifact is read.)
    trace: bootedLocally ? 'retain-on-failure' : 'off',
    screenshot: bootedLocally ? 'only-on-failure' : 'off',
    video: 'off',
  },
  projects: [
    // Signs the smoke account in through the real form and saves the session
    // the smoke specs reuse.
    {
      name: 'setup',
      testMatch: /auth\.setup\.ts/,
      use: { ...devices['Desktop Chrome'], storageState: { cookies: [], origins: [] } },
    },
    {
      name: 'chromium',
      use: { ...devices['Desktop Chrome'] },
      testIgnore: [/journeys\.spec\.ts/, /auth\.setup\.ts/, /gates\//],
      dependencies: ['setup'],
    },
    ...(journeys
      ? [
          {
            name: 'journeys-desktop',
            testMatch: /journeys\.spec\.ts/,
            timeout: 120_000,
            use: { ...devices['Desktop Chrome'], ...journeyUse },
          },
          {
            name: 'journeys-mobile',
            testMatch: /journeys\.spec\.ts/,
            timeout: 120_000,
            use: { ...devices['Pixel 7'], ...journeyUse },
          },
          // Gates on the same boot (e2e/gates/): third parties unreachable,
          // accessibility, performance budgets. Same two viewports.
          {
            name: 'gates-desktop',
            testMatch: /gates\/.*\.spec\.ts/,
            timeout: 120_000,
            use: { ...devices['Desktop Chrome'], ...journeyUse },
          },
          {
            name: 'gates-mobile',
            testMatch: /gates\/.*\.spec\.ts/,
            timeout: 120_000,
            use: { ...devices['Pixel 7'], ...journeyUse },
          },
        ]
      : []),
  ],
  // Started for the journeys only: local stand-ins for Azure, Nominatim and
  // SMTP (e2e/support/stubs.mjs) and the test-data door (e2e/support/backdoor.rb).
  // The app only calls the stubs while a journey is running, so starting them
  // here, after the app is already up, is early enough.
  webServer: journeys
    ? [
        {
          command: 'node e2e/support/stubs.mjs',
          url: `http://127.0.0.1:${process.env.E2E_STUB_PORT || 4010}/health`,
          reuseExistingServer: !process.env.CI,
          timeout: 30_000,
        },
        {
          command: 'bin/rails runner e2e/support/backdoor.rb',
          url: `http://127.0.0.1:${process.env.E2E_BACKDOOR_PORT || 4011}/health`,
          reuseExistingServer: !process.env.CI,
          timeout: 120_000,
        },
      ]
    : undefined,
});
