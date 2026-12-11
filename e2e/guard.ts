import { test as base, expect, type BrowserContext } from '@playwright/test';

// Every smoke spec imports `test` from here instead of from @playwright/test.
// The suite runs against production with a real login, so what it may send is
// a property of the harness rather than a promise in a comment. For every
// test, any request to the app that
//
//   * is not a GET/HEAD (a form post, a like, a delete, a tour completion...), or
//   * targets Skipper (/ai/...: a prompt is a paid Azure call),
//
// is aborted in the browser before it leaves the machine, and the test then
// fails naming the request. Requests to other origins (fonts, map tiles) are
// left alone.
//
// A test that has to write says exactly what, up front:
//
//   test.use({ guard: { allowWrites: ['POST /users/sign_in'], smokeToken: true } });
//
// `allowWrites` lists "METHOD /path" pairs. `allowSkipperPage` lets the Skipper
// page be opened (GET only: a prompt, which is a POST, can never be allowed).
// `smokeToken` adds the X-Smoke-Test-Token header to the sign-in and sign-up
// POSTs, the only two requests on which the server honors it, and to nothing
// else: never to another request, never to another origin.
const READ_METHODS = ['GET', 'HEAD', 'OPTIONS'];
const TOKEN_REQUESTS = ['POST /users/sign_in', 'POST /users'];

export type GuardOptions = { allowWrites?: string[]; allowSkipperPage?: boolean; smokeToken?: boolean };

export const isSkipperPath = (path: string) => path === '/ai' || path.startsWith('/ai/');

// Installs the guard on a browser context and returns the (live) list of
// requests it has blocked.
export async function installReadOnlyGuard(
  context: BrowserContext,
  baseURL: string,
  options: GuardOptions = {},
): Promise<string[]> {
  const origin = new URL(baseURL).origin;
  const blocked: string[] = [];
  const token = options.smokeToken ? process.env.SMOKE_TEST_TOKEN : undefined;

  await context.route(
    (url) => url.origin === origin,
    async (route) => {
      const request = route.request();
      const path = new URL(request.url()).pathname;
      const call = `${request.method()} ${path}`;
      const read = READ_METHODS.includes(request.method());

      const allowed = isSkipperPath(path)
        ? read && options.allowSkipperPage === true
        : read || (options.allowWrites ?? []).includes(call);
      if (!allowed) {
        blocked.push(call);
        await route.abort('blockedbyclient');
        return;
      }
      if (token && TOKEN_REQUESTS.includes(call)) {
        await route.continue({ headers: { ...request.headers(), 'X-Smoke-Test-Token': token } });
        return;
      }
      await route.fallback();
    },
  );

  return blocked;
}

export const test = base.extend<{ guard: GuardOptions; readOnlyGuard: void }>({
  guard: [{}, { option: true }],
  readOnlyGuard: [
    async ({ context, baseURL, guard }, use) => {
      if (!baseURL) throw new Error('The guard needs a baseURL (SMOKE_BASE_URL).');
      const blocked = await installReadOnlyGuard(context, baseURL, guard);

      await use();

      expect(blocked, 'requests the smoke suite is not allowed to send were blocked').toEqual([]);
    },
    { auto: true },
  ],
});

export { expect };
