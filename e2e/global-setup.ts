import { chromium, expect, type FullConfig } from '@playwright/test';
import path from 'node:path';

const AUTH_FILE = path.join(__dirname, '.auth', 'user.json');

// Logs in once as the dedicated smoke account and saves the authenticated
// session to e2e/.auth/user.json, which the spec files reuse via
// `storageState`. The X-Smoke-Test-Token header lets the login POST skip
// Cloudflare Turnstile on the live site (server-side, account-scoped bypass).
export default async function globalSetup(_config: FullConfig) {
  const baseURL = process.env.SMOKE_BASE_URL;
  const email = process.env.SMOKE_TEST_EMAIL;
  const password = process.env.SMOKE_TEST_PASSWORD;
  const token = process.env.SMOKE_TEST_TOKEN;

  if (!baseURL || !email || !password || !token) {
    throw new Error(
      'Smoke suite requires SMOKE_BASE_URL, SMOKE_TEST_EMAIL, SMOKE_TEST_PASSWORD and SMOKE_TEST_TOKEN.',
    );
  }

  const browser = await chromium.launch();
  const context = await browser.newContext({
    baseURL,
    extraHTTPHeaders: { 'X-Smoke-Test-Token': token },
  });
  const page = await context.newPage();

  await page.goto('/users/sign_in');

  // @material/web fields are form-associated custom elements; focus the host
  // and type so the inner shadow input syncs (plain fill() is unreliable).
  const emailField = page.locator('#user_email');
  await emailField.click();
  await emailField.pressSequentially(email);

  const passwordField = page.locator('#user_password');
  await passwordField.click();
  await passwordField.pressSequentially(password);

  await page.locator('md-filled-button[type="submit"]').click();

  // A successful sign-in lands on the feed; failure bounces to the landing page.
  await page.waitForURL('**/feed', { timeout: 15_000 });
  await expect(page).toHaveURL(/\/feed/);

  await context.storageState({ path: AUTH_FILE });
  await browser.close();
}
