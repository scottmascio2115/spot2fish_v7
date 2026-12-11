import { test as base, expect } from '@playwright/test';
import { installReadOnlyGuard } from './guard';

// Proves the read-only guard (e2e/guard.ts) really stops what it claims to.
// Uses the plain Playwright `test` and installs the guard by hand, so the
// blocked requests can be asserted instead of failing the test. Safe against
// production: every request below is aborted inside the browser and never
// reaches the server.
base.describe('read-only guard', () => {
  base('aborts writes and Skipper requests before they leave the browser', async ({ browser, baseURL }) => {
    const context = await browser.newContext({ baseURL, storageState: { cookies: [], origins: [] } });
    const blocked = await installReadOnlyGuard(context, baseURL!);
    const page = await context.newPage();
    const seenByNetwork: string[] = [];
    // Requests to the app that completed (other origins, such as the landing
    // page's video embed, are not the guard's business).
    const origin = new URL(baseURL!).origin;
    page.on('requestfinished', (request) => {
      const url = new URL(request.url());
      if (url.origin === origin) seenByNetwork.push(`${request.method()} ${url.pathname}`);
    });

    const landing = await page.goto('/');
    expect(landing?.status()).toBe(200);

    const attempt = (path: string, method: string) =>
      page.evaluate(
        async ([url, verb]) => {
          try {
            await fetch(url, { method: verb });
            return 'sent';
          } catch {
            return 'blocked';
          }
        },
        [path, method],
      );

    expect(await attempt('/ai/fishing_guide', 'POST')).toBe('blocked');
    expect(await attempt('/ai/fishing_guide', 'GET')).toBe('blocked');
    expect(await attempt('/spots', 'POST')).toBe('blocked');
    expect(await attempt('/users/sign_out', 'DELETE')).toBe('blocked');
    expect(await attempt('/me', 'PATCH')).toBe('blocked');
    // Reads still go through.
    expect(await attempt('/robots.txt', 'GET')).toBe('sent');

    expect(blocked).toEqual([
      'POST /ai/fishing_guide',
      'GET /ai/fishing_guide',
      'POST /spots',
      'DELETE /users/sign_out',
      'PATCH /me',
    ]);
    expect(seenByNetwork.filter((entry) => !entry.startsWith('GET ') || entry.includes('/ai/'))).toEqual([]);

    await context.close();
  });
});
