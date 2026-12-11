import { defineConfig, devices } from '@playwright/test';

// End-to-end smoke suite. It runs against whatever SMOKE_BASE_URL points at:
//   * a DEPLOYED environment (true production) - the "Production smoke tests"
//     workflow (.github/workflows/smoke.yml), configured from repository secrets;
//   * a locally booted app in the `test` environment - the `e2e` job in
//     .github/workflows/ci.yml, which starts `bin/rails server` on
//     http://127.0.0.1:3100, seeds it (`rake smoke_test:setup` + e2e/ci_seed.rb)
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

export default defineConfig({
  testDir: './e2e',
  globalSetup: './e2e/global-setup.ts',
  timeout: 30_000,
  expect: { timeout: 10_000 },
  retries: 1,
  forbidOnly: !!process.env.CI,
  reporter: [['list'], ['html', { open: 'never' }]],
  use: {
    baseURL,
    storageState: 'e2e/.auth/user.json',
    extraHTTPHeaders: smokeToken ? { 'X-Smoke-Test-Token': smokeToken } : {},
    trace: 'on-first-retry',
    screenshot: 'only-on-failure',
  },
  projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'] } }],
});
