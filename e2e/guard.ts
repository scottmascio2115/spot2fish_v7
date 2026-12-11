import { test as base, expect, type BrowserContext } from '@playwright/test';

// Every spec in this directory imports `test` from here instead of from
// @playwright/test. The suite runs against production with a real login, so it
// must be read-only, and this makes that a property of the harness rather than
// a promise in a comment: for every test, any request to the app that
//
//   * is not a GET/HEAD (a form post, a like, a delete, a tour completion...), or
//   * targets Skipper (/ai/...: opening the chat creates a row, and a prompt is
//     a paid Azure call),
//
// is aborted in the browser before it leaves the machine, and the test then
// fails naming the request. Requests to other origins (fonts, map tiles) are
// left alone. The one write the suite needs, the sign-in POST for the dedicated
// smoke account, happens in global-setup.ts, outside any test.
const READ_METHODS = ['GET', 'HEAD', 'OPTIONS'];

export const isSkipperPath = (path: string) => path === '/ai' || path.startsWith('/ai/');

// Installs the guard on a browser context and returns the (live) list of
// requests it has blocked.
export async function installReadOnlyGuard(context: BrowserContext, baseURL: string): Promise<string[]> {
  const origin = new URL(baseURL).origin;
  const blocked: string[] = [];

  await context.route(
    (url) => url.origin === origin,
    async (route) => {
      const request = route.request();
      const path = new URL(request.url()).pathname;
      if (!READ_METHODS.includes(request.method()) || isSkipperPath(path)) {
        blocked.push(`${request.method()} ${path}`);
        await route.abort('blockedbyclient');
        return;
      }
      await route.fallback();
    },
  );

  return blocked;
}

export const test = base.extend<{ readOnlyGuard: void }>({
  readOnlyGuard: [
    async ({ context, baseURL }, use) => {
      if (!baseURL) throw new Error('The read-only guard needs a baseURL (SMOKE_BASE_URL).');
      const blocked = await installReadOnlyGuard(context, baseURL);

      await use();

      expect(blocked, 'the smoke suite is read-only and never reaches Skipper; these requests were blocked').toEqual([]);
    },
    { auto: true },
  ],
});

export { expect };
