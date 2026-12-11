import { type FullConfig } from '@playwright/test';

// Fails fast, and by name, when the suite is not configured. Signing in is not
// done here any more: it is a test of its own (e2e/auth.setup.ts), run before
// everything else, so a broken sign-in is reported like any other failure.
export default async function globalSetup(_config: FullConfig) {
  const missing = ['SMOKE_BASE_URL', 'SMOKE_TEST_EMAIL', 'SMOKE_TEST_PASSWORD', 'SMOKE_TEST_TOKEN']
    .filter((name) => !process.env[name])
    .join(', ');
  if (missing) throw new Error(`Smoke suite is missing: ${missing}.`);
}
