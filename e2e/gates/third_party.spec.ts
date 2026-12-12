import { test, expect, type Browser, type Page, type TestInfo } from '@playwright/test';
import { navigate, newVisitor, runId, seedAnglers, signIn, type Angler, type ThirdParty } from '../support/journey';

// Nothing a page needs to become usable may depend on another company's
// server. Every host that is not this app is made unreachable, two ways:
//
//   hang    the request is accepted and never answered (a stalled or
//           black-holed host). This is the case that used to freeze the app: a
//           render-blocking font stylesheet that never arrived kept the
//           deferred bundle from running, so Turbo never started and the iOS
//           shell sat on its spinner.
//   refuse  the connection fails at once.
//
// Each page must then, within INTERACTIVE_BUDGET_MS of the navigation starting:
// paint, start Turbo, connect a Stimulus controller; and a link on it must be
// followed by Turbo (same document, no full reload). Checked signed out, signed
// in, as an admin, and in the iOS shell's `:app` variant (Turbo Native user
// agent), at both viewports (the two `gates-*` projects).
const INTERACTIVE_BUDGET_MS = 4_000;
const NATIVE_AGENT = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 '
  + '(KHTML, like Gecko) Mobile/15E148 Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS;';

type Runtime = {
  Turbo?: { session?: { started?: boolean } };
  Stimulus?: { controllers: unknown[] };
  sameDocument?: boolean;
};

// Milliseconds from the start of the navigation until the page is usable.
async function timeToInteractive(page: Page, path: string): Promise<number> {
  // `commit`: the load event (and, with a blocked bundle, DOMContentLoaded)
  // may never come while a third party hangs; that is the point.
  await page.goto(path, { waitUntil: 'commit' });
  const handle = await page.waitForFunction(() => {
    const runtime = window as unknown as Runtime;
    const painted = performance.getEntriesByName('first-contentful-paint').length > 0;
    const interactive = runtime.Turbo?.session?.started === true && (runtime.Stimulus?.controllers.length ?? 0) > 0;
    return painted && interactive ? performance.now() : false;
  }, undefined, { timeout: INTERACTIVE_BUDGET_MS, polling: 50 }).catch(() => null);
  expect(handle, `${path} did not paint and start Turbo + Stimulus within ${INTERACTIVE_BUDGET_MS}ms `
    + 'with third-party hosts unreachable').not.toBeNull();
  return Math.round((await handle!.jsonValue()) as number);
}

// Nothing in <head> that blocks rendering or the deferred bundle may come from
// another origin: no stylesheet, no script without async/defer.
async function expectNoThirdPartyBlockers(page: Page): Promise<void> {
  const blockers = await page.evaluate(() => {
    const foreign = (url: string) => new URL(url, location.href).origin !== location.origin;
    const sheets = [...document.querySelectorAll<HTMLLinkElement>('link[rel~="stylesheet"]')]
      .filter((link) => foreign(link.href)).map((link) => `stylesheet ${link.href}`);
    const scripts = [...document.querySelectorAll<HTMLScriptElement>('script[src]')]
      .filter((script) => foreign(script.src) && !script.async && !script.defer && script.type !== 'module')
      .map((script) => `script ${script.src}`);
    return [...sheets, ...scripts];
  });
  expect(blockers, 'render-blocking third-party resources').toEqual([]);
}

// Follows a link and proves Turbo handled it: the document is the same one.
// `nav` is a primary-navigation destination, reached the way each viewport
// offers it (app bar, or the phone's bottom bar), which also waits for the
// self-hosted icon font: the bar only fits once its icons are glyphs.
async function expectTurboNavigation(page: Page, testInfo: TestInfo, visit: Visit): Promise<void> {
  await page.evaluate(() => { (window as unknown as Runtime).sameDocument = true; });
  if (visit.nav) {
    await navigate(page, testInfo, visit.nav);
  } else {
    await page.locator(visit.link!).first().click({ timeout: 10_000 });
    await expect(page).toHaveURL(visit.destination!);
  }
  expect(await page.evaluate(() => (window as unknown as Runtime).sameDocument), 'navigation was a Turbo visit').toBe(true);
}

type Visit = {
  name: string; path: string; as?: 'angler' | 'admin'; native?: boolean;
  nav?: string; link?: string; destination?: RegExp;
};

const VISITS: Visit[] = [
  { name: 'landing page, signed out', path: '/', link: 'a[href="/fishing-spots/map"]:visible', destination: /\/fishing-spots\/map$/ },
  { name: 'sign-in page, signed out', path: '/users/sign_in', link: 'a[href="/users/password/new"]:visible', destination: /\/users\/password\/new$/ },
  { name: 'public spots map, signed out', path: '/fishing-spots/map', link: '.m3-public-nav a[href="/faq"]', destination: /\/faq$/ },
  { name: 'feed, signed in', path: '/feed', as: 'angler', nav: '/spots' },
  { name: 'spots (map page), signed in', path: '/spots', as: 'angler', nav: '/discover' },
  { name: 'admin dashboard', path: '/admin', as: 'admin', link: 'a[href="/admin/reports"]:visible', destination: /\/admin\/reports$/ },
  { name: 'app variant: sign-in page', path: '/users/sign_in', native: true, link: 'a[href="/users/password/new"]:visible', destination: /\/users\/password\/new$/ },
  { name: 'app variant: feed, signed in', path: '/feed', as: 'angler', native: true, link: "[aria-label='Filter feed by type'] a >> nth=1", destination: /\/feed\?type=/ },
  { name: 'app variant: public spots', path: '/fishing-spots', native: true, link: 'a[href^="/fishing-spots/"]:visible', destination: /\/fishing-spots\/.+/ },
];

async function open(browser: Browser, visit: Visit, mode: ThirdParty, people: Record<string, Angler>, seen: string[]): Promise<Page> {
  const context = await newVisitor(browser, { thirdParty: mode, seen, userAgent: visit.native ? NATIVE_AGENT : undefined });
  const page = await context.newPage();
  if (visit.as) await signIn(page, people[visit.as].email);
  return page;
}

test.describe.configure({ mode: 'parallel' });

for (const mode of ['hang', 'refuse'] as ThirdParty[]) {
  test.describe(`third-party hosts unreachable (${mode})`, () => {
    let people: Record<string, Angler>;

    // Playwright reads fixtures from the destructuring; this hook needs none.
    // eslint-disable-next-line no-empty-pattern
    test.beforeAll(async ({}, testInfo) => {
      ({ anglers: people } = await seedAnglers(runId(testInfo), [{ key: 'angler' }, { key: 'admin', admin: true }]));
    });

    for (const visit of VISITS) {
      test(`${visit.name} becomes interactive`, async ({ browser }, testInfo) => {
        const seen: string[] = [];
        const page = await open(browser, visit, mode, people, seen);

        const milliseconds = await timeToInteractive(page, visit.path);
        testInfo.annotations.push({ type: 'time-to-interactive', description: `${milliseconds}ms` });
        console.log(`[third-party ${mode}] ${testInfo.project.name} ${visit.name}: interactive in ${milliseconds}ms`
          + ` (${new Set(seen.map((url) => new URL(url).host)).size} third-party host(s) unreachable)`);

        await expectNoThirdPartyBlockers(page);
        // Variant check: the shell's layout has no web navigation chrome.
        await expect(page.locator('body.hotwire-native')).toHaveCount(visit.native ? 1 : 0);
        await expectTurboNavigation(page, testInfo, visit);
        await page.context().close();
      });
    }
  });
}
