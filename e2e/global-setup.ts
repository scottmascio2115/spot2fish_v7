import { type FullConfig } from '@playwright/test';
import fs from 'node:fs';
import path from 'node:path';

// Fails fast, and by name, when the suite is not configured. Signing in is not
// done here any more: it is a test of its own (e2e/auth.setup.ts), run before
// everything else, so a broken sign-in is reported like any other failure.
export default async function globalSetup(_config: FullConfig) {
  const missing = ['SMOKE_BASE_URL', 'SMOKE_TEST_EMAIL', 'SMOKE_TEST_PASSWORD', 'SMOKE_TEST_TOKEN']
    .filter((name) => !process.env[name])
    .join(', ');
  if (missing) throw new Error(`Smoke suite is missing: ${missing}.`);

  // The gates (e2e/gates/) share one seeded world per run, handed between
  // worker processes through this file (e2e/support/gates.ts): start clean.
  const world = path.resolve(__dirname, '..', 'tmp', 'e2e-gates-world.json');
  for (const file of [world, `${world}.lock`, `${world}.partial`]) fs.rmSync(file, { force: true });
}
