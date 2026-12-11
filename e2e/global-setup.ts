import { chromium, type FullConfig } from '@playwright/test';
import path from 'node:path';

const AUTH_FILE = path.join(__dirname, '.auth', 'user.json');

// Logs in once as the dedicated smoke account and saves the authenticated
// session to e2e/.auth/user.json, which the spec files reuse via
// `storageState` (global-teardown.ts deletes it). The X-Smoke-Test-Token header
// lets the login POST skip Cloudflare Turnstile on the live site (server-side,
// account-scoped bypass). This POST is the only write the suite ever sends:
// signing in as the smoke account mails nothing (AccountChangeNotices skips
// smoke accounts) and the specs themselves are held read-only by e2e/guard.ts.
export default async function globalSetup(_config: FullConfig) {
  const baseURL = process.env.SMOKE_BASE_URL;
  const email = process.env.SMOKE_TEST_EMAIL;
  const password = process.env.SMOKE_TEST_PASSWORD;
  const token = process.env.SMOKE_TEST_TOKEN;

  if (!baseURL || !email || !password || !token) {
    const missing = ['SMOKE_BASE_URL', 'SMOKE_TEST_EMAIL', 'SMOKE_TEST_PASSWORD', 'SMOKE_TEST_TOKEN']
      .filter((name) => !process.env[name])
      .join(', ');
    throw new Error(`Smoke suite is missing: ${missing}.`);
  }

  // Nothing thrown from here may carry a credential or the host into the job
  // log: Playwright errors quote URLs and call arguments.
  const scrub = (text: string) =>
    [token, password, email, new URL(baseURL).host].reduce((out, secret) => out.split(secret).join('[redacted]'), text);

  const browser = await chromium.launch();
  try {
    const context = await browser.newContext({ baseURL });
    // The token rides on the login POST to the app and on nothing else: not on
    // other requests, and never to another origin.
    const origin = new URL(baseURL).origin;
    await context.route(
      (url) => url.origin === origin && url.pathname === '/users/sign_in',
      async (route) => {
        const request = route.request();
        if (request.method() !== 'POST') return route.fallback();
        await route.continue({ headers: { ...request.headers(), 'X-Smoke-Test-Token': token } });
      },
    );
    const page = await context.newPage();

    const response = await page.goto('/users/sign_in');
    if (response?.status() !== 200) throw new Error(`The sign-in page answered ${response?.status()}.`);

    // @material/web fields are form-associated custom elements; focus the host
    // and type so the inner shadow input syncs (plain fill() is unreliable).
    const emailField = page.locator('#user_email');
    await emailField.click();
    await emailField.pressSequentially(email);

    const passwordField = page.locator('#user_password');
    await passwordField.click();
    await passwordField.pressSequentially(password);

    await page.locator('md-filled-button[type="submit"]').click();

    // A successful sign-in lands on the feed. A failed one bounces to the
    // landing page (wrong password, Turnstile bypass not honored), and an
    // account that has not agreed to the terms is signed straight back out.
    try {
      await page.waitForURL('**/feed', { timeout: 15_000 });
    } catch {
      const alert = (await page.locator('[role="alert"], .alert, .m3-snackbar').first().textContent().catch(() => null)) ?? '';
      throw new Error(
        `Sign-in did not reach the feed; ended on ${new URL(page.url()).pathname}. ${alert.trim().slice(0, 200)}`,
      );
    }

    await context.storageState({ path: AUTH_FILE });
  } catch (error) {
    throw new Error(scrub(error instanceof Error ? error.message : String(error)));
  } finally {
    await browser.close();
  }
}
