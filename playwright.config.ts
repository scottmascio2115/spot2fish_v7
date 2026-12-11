import { defineConfig, devices } from '@playwright/test';
import { bootedLocally } from './e2e/support/target';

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
// The bypass token is sent on every request as X-Smoke-Test-Token; the server
// only honors it on the login POST for the configured smoke email, so it is
// inert everywhere else.
const baseURL = process.env.SMOKE_BASE_URL;
const smokeToken = process.env.SMOKE_TEST_TOKEN;

// The journey suite (e2e/journeys.spec.ts) signs up, posts, uploads, blocks and
// deletes, so it only ever runs against the app the CI `e2e` job boots for it
// (E2E_JOURNEYS=1, set there and nowhere else). Without the variable the spec
// is not even collected: the scheduled production smoke run stays read-only.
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
  reporter: [['list'], ['html', { open: 'never' }], ['./e2e/support/retry-reporter.ts']],
  use: {
    baseURL,
    storageState: 'e2e/.auth/user.json',
    extraHTTPHeaders: smokeToken ? { 'X-Smoke-Test-Token': smokeToken } : {},
    trace: 'on-first-retry',
    screenshot: 'only-on-failure',
  },
  projects: [
    { name: 'chromium', use: { ...devices['Desktop Chrome'] }, testIgnore: /journeys\.spec\.ts/ },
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
