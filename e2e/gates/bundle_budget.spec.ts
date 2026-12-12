import { test, expect } from '@playwright/test';
import { spawnSync } from 'node:child_process';
import path from 'node:path';

// Bundle size budgets, enforced in the Playwright job. The measuring and the
// numbers live in script/bundle_budget.mjs (`yarn budget` runs the same check):
// the production JavaScript bundles and the stylesheet, gzipped, each against
// its own ceiling. No browser is involved, so it runs once (desktop project).
test('JavaScript and CSS bundles are within their size budgets', async ({}, testInfo) => { // eslint-disable-line no-empty-pattern
  // test-off: bundle sizes do not depend on the viewport | tracking: runs in the gates-desktop project on every Playwright run
  test.skip(testInfo.project.name !== 'gates-desktop', 'viewport-independent: measured once');

  const run = spawnSync('node', ['script/bundle_budget.mjs'], { cwd: path.resolve(__dirname, '..', '..'), encoding: 'utf8' });
  console.log(run.stdout);

  expect(run.status, `${run.stdout}\n${run.stderr}`).toBe(0);
});
