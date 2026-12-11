import { test, expect } from '@playwright/test';

// Public, logged-out surfaces. Clear the stored auth so these run as a guest.
test.describe('public pages', () => {
  test.use({ storageState: { cookies: [], origins: [] } });

  test('landing page responds', async ({ page }) => {
    const response = await page.goto('/');
    expect(response?.ok()).toBeTruthy();
  });

  test('discover page responds', async ({ page }) => {
    const response = await page.goto('/discover');
    expect(response?.ok()).toBeTruthy();
  });
});

// Authenticated surfaces, using the session saved by global-setup.
test.describe('authenticated', () => {
  test('feed loads for the smoke account', async ({ page }) => {
    await page.goto('/feed');
    // Stayed on the feed rather than bouncing to the sign-in page.
    await expect(page).toHaveURL(/\/feed/);
    await expect(page).not.toHaveURL(/sign_in/);
  });

  // Read-only GETs for the newer surfaces — confirm they render for an
  // authenticated angler instead of erroring or bouncing to sign-in.
  for (const [name, path, pattern] of [
    ['trophy case', '/trophies', /\/trophies/],
    ['catch logbook', '/catches', /\/catches/],
    ['profile editor', '/me/edit', /\/me\/edit/],
  ] as const) {
    test(`${name} loads for the smoke account`, async ({ page }) => {
      await page.goto(path);
      await expect(page).toHaveURL(pattern);
      await expect(page).not.toHaveURL(/sign_in/);
    });
  }
});

// Ephemeral write flow against production. OFF by default — opt in with
// SMOKE_WRITE=1 once the selectors below (map click + delete control) are
// confirmed against the live DOM. The spot is created PRIVATE (never reaches
// Discover), deleted in afterEach even on failure, and any leftover is hidden by
// the user's `smoke_test` flag and swept by `rake smoke_test:cleanup`.
const writeEnabled = process.env.SMOKE_WRITE === '1';

test.describe('ephemeral write flow', () => {
  // test-off: writing to production from a schedule is opt-in (SMOKE_WRITE=1) |
  // tracking: creating and deleting a spot is covered on every PR by e2e/journeys.spec.ts and spec/system
  test.skip(!writeEnabled, 'Set SMOKE_WRITE=1 after confirming the create/delete selectors.');

  let createdSpotUrl: string | null = null;

  test.afterEach(async ({ page }) => {
    if (!createdSpotUrl) return;
    // Best-effort UI cleanup; the server-side sweeper is the real safety net.
    await page.goto(createdSpotUrl);
    const del = page.getByRole('button', { name: /delete/i });
    if (await del.count()) {
      page.once('dialog', (dialog) => dialog.accept());
      await del.first().click();
    }
    createdSpotUrl = null;
  });

  test('creates then removes a private spot', async ({ page }) => {
    const name = `smoke-${Date.now()}`;
    await page.goto('/spots/new');

    const nameField = page.locator('#spot_name');
    await nameField.click();
    await nameField.pressSequentially(name);

    // lat/long are readonly and set by clicking the Leaflet map.
    await page.locator('.leaflet-container').click({ position: { x: 160, y: 160 } });

    // Visibility defaults to private — leave it, so this never hits Discover.
    await page.locator('md-filled-button[type="submit"]').click();

    await expect(page.getByText(name)).toBeVisible();
    createdSpotUrl = page.url();
  });
});
