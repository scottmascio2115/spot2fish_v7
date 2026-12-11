import { test, expect, type Page } from '@playwright/test';

// Pages every visual review covers, plus any the card adds via VISUAL_PATHS.
// The feed takes a fixed seed and anchor so both runs compose the same page.
const FIXED_ANCHOR = 1_767_225_600; // 2026-01-01T00:00:00Z
const GUEST_PATHS = ['/', '/discover'];
const ANGLER_PATHS = [
  `/feed?seed=1&at=${FIXED_ANCHOR}`,
  '/spots',
  '/catches',
  '/trophies',
  '/trips',
  '/profiles',
  '/me/edit',
];
const ADMIN_PATHS = ['/admin'];
const EXTRA_PATHS = (process.env.VISUAL_PATHS ?? '')
  .split(',')
  .map((p) => p.trim())
  .filter(Boolean);

// Things that differ between two runs of the same code: clocks, relative
// times, map tiles from OpenStreetMap, charts, the onboarding tour.
const MASKS = [
  'time',
  '[data-visual-mask]',
  '.leaflet-container',
  'canvas',
  '.shepherd-element',
  'iframe',
];

const slug = (path: string) => path.replace(/[^a-z0-9]+/gi, '_').replace(/^_|_$/g, '') || 'root';

async function signIn(page: Page, admin = false) {
  // Development-only passwordless login (DevSessionsController).
  const response = await page.request.post('/dev/login', { form: admin ? { admin: '1' } : {} });
  expect(response.ok(), 'dev login must be available: run the app in development').toBeTruthy();
}

async function capture(page: Page, path: string) {
  const response = await page.goto(path);
  expect(response?.status(), `${path} should render`).toBeLessThan(400);
  await page.waitForLoadState('networkidle');
  await expect(page).toHaveScreenshot(`${slug(path)}.png`, {
    fullPage: true,
    mask: MASKS.map((selector) => page.locator(selector)),
  });
}

test.describe('guest', () => {
  for (const path of GUEST_PATHS) {
    test(`guest ${path}`, async ({ page }) => capture(page, path));
  }
});

test.describe('angler', () => {
  test.beforeEach(async ({ page }) => signIn(page));
  for (const path of [...ANGLER_PATHS, ...EXTRA_PATHS]) {
    test(`angler ${path}`, async ({ page }) => capture(page, path));
  }
});

test.describe('admin', () => {
  test.beforeEach(async ({ page }) => signIn(page, true));
  for (const path of ADMIN_PATHS) {
    test(`admin ${path}`, async ({ page }) => capture(page, path));
  }
});
