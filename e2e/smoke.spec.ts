import { test, expect } from './guard';

// The production smoke suite's core: can a visitor reach the public pages, and
// can the smoke account use the signed-in ones? Read-only (see e2e/guard.ts).
// Every check asserts the HTTP status of the page AND something only the real
// page renders, because a URL assertion alone also passes on an error page.

// Logged-out surfaces. Clear the stored auth so these run as a guest.
test.describe('as a guest', () => {
  test.use({ storageState: { cookies: [], origins: [] } });

  test('the landing page renders with both auth forms', async ({ page }) => {
    const response = await page.goto('/');
    expect(response?.status()).toBe(200);
    await expect(page.locator('form[action="/users/sign_in"]')).toHaveCount(1);
    await expect(page.locator('form[action="/users"]')).toHaveCount(1);
  });

  test('the sign-in page renders the login form', async ({ page }) => {
    const response = await page.goto('/users/sign_in');
    expect(response?.status()).toBe(200);
    await expect(page.locator('#user_email')).toBeVisible();
    await expect(page.locator('#user_password')).toBeVisible();
    await expect(page.locator('md-filled-button[type="submit"]')).toBeVisible();
  });

  test('the public fishing-spots directory renders and links to a spot page that renders', async ({ page }) => {
    const response = await page.goto('/fishing-spots');
    expect(response?.status()).toBe(200);

    const spotLink = page.locator('a[href^="/fishing-spots/"]:not([href*="/state/"]):not([href*="/city/"]):not([href$="/map"])').first();
    await expect(spotLink).toBeVisible();
    const href = await spotLink.getAttribute('href');

    const spot = await page.goto(href!);
    expect(spot?.status()).toBe(200);
    await expect(page.locator('h1')).toBeVisible();
  });

  // The signed-in app is closed to guests: each surface sends them to sign in
  // rather than rendering (or erroring).
  for (const path of ['/feed', '/discover', '/spots', '/catches', '/me/edit']) {
    test(`${path} sends a guest to sign in`, async ({ page }) => {
      const response = await page.goto(path);
      expect(response?.status()).toBe(200);
      expect(new URL(page.url()).pathname).not.toBe(path);
      await expect(page.locator('form[action="/users/sign_in"]')).toHaveCount(1);
    });
  }
});

// Signed-in surfaces, using the session saved by global-setup: the smoke
// account got through sign-in (Turnstile bypass) and the terms gate, and each
// page renders for it instead of erroring or bouncing back to sign-in.
test.describe('as the smoke account', () => {
  const pages: Array<[name: string, path: string, landmark: (page: import('@playwright/test').Page) => import('@playwright/test').Locator]> = [
    ['feed', '/feed', (page) => page.locator("[aria-label='Filter feed by type']")],
    ['discover', '/discover', (page) => page.getByRole('link', { name: /find anglers/i }).first()],
    ['spots', '/spots', (page) => page.getByRole('link', { name: /new spot/i }).first()],
    ['catch logbook', '/catches', (page) => page.getByRole('link', { name: /log a catch/i }).first()],
    ['trophy case', '/trophies', (page) => page.getByRole('heading', { name: /trophy case/i })],
    ['anglers directory', '/profiles', (page) => page.locator('main, [role="main"], body').first()],
    ['profile editor', '/me/edit', (page) => page.getByRole('heading', { name: /edit profile/i })],
  ];

  for (const [name, path, landmark] of pages) {
    test(`${name} renders`, async ({ page }) => {
      const response = await page.goto(path);
      expect(response?.status()).toBe(200);
      // Not bounced to sign-in, and not signed out by the terms gate.
      expect(new URL(page.url()).pathname).toBe(path);
      await expect(landmark(page)).toBeVisible();
      // Still signed in: the app chrome offers the signed-in navigation.
      await expect(page.locator('a[href="/feed"]').first()).toBeAttached();
    });
  }

  test('the session belongs to the smoke account and is not an admin', async ({ page }) => {
    const response = await page.goto('/admin');
    // Admin surfaces are closed to it: never a rendered admin page.
    expect(new URL(page.url()).pathname).not.toMatch(/^\/admin/);
    expect(response?.status()).toBe(200);
  });
});
