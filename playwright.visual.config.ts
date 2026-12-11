import { defineConfig, devices } from '@playwright/test';

// Visual diff for the feature loop's visual-reviewer agent. NOT part of the
// smoke suite (playwright.config.ts) and never pointed at production: it signs
// in through the development-only /dev/login.
//
//   1. Boot origin/main on a port, then capture the baseline:
//        VISUAL_BASE_URL=http://127.0.0.1:3101 VISUAL_SNAPSHOT_DIR=tmp/visual/<card> \
//          npx playwright test -c playwright.visual.config.ts --update-snapshots
//   2. Boot the card branch on the same database, then compare:
//        VISUAL_BASE_URL=http://127.0.0.1:3101 VISUAL_SNAPSHOT_DIR=tmp/visual/<card> \
//          npx playwright test -c playwright.visual.config.ts
//      Failures write expected/actual/diff PNGs under tmp/visual/<card>/results.
//
// Extra pages for a card: VISUAL_PATHS="/spots/new,/trips" (comma-separated).
const snapshotDir = process.env.VISUAL_SNAPSHOT_DIR ?? 'tmp/visual/default';

export default defineConfig({
  testDir: './e2e-visual',
  outputDir: `${snapshotDir}/results`,
  snapshotPathTemplate: `${snapshotDir}/baseline/{projectName}/{arg}{ext}`,
  timeout: 45_000,
  retries: 0,
  workers: 1,
  reporter: [['list']],
  expect: {
    toHaveScreenshot: { maxDiffPixelRatio: 0.01, animations: 'disabled', caret: 'hide' },
  },
  use: {
    baseURL: process.env.VISUAL_BASE_URL ?? 'http://127.0.0.1:3101',
    trace: 'off',
  },
  projects: [
    { name: 'desktop', use: { ...devices['Desktop Chrome'] } },
    { name: 'mobile', use: { ...devices['Pixel 7'] } },
  ],
});
