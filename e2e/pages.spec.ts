import { test, expect } from './guard';
import { bootedLocally } from './support/smoke';
import type { Locator, Page, APIRequestContext } from '@playwright/test';

// Every page the app serves, opened once, read-only. It runs wherever the
// smoke suite runs: in the CI `e2e` job against the app booted on the runner,
// and in the post-deploy gate against production. So a page that renders in
// CI but 404s (or errors) once deployed fails the release, not a visitor.
//
// Each check asserts the HTTP status AND something only the real page renders
// (a heading, a form, a JSON key), because a 200 alone also passes on an error
// page that forgot its status. Nothing here posts: the guard (e2e/guard.ts)
// aborts and fails on any write, and Skipper is opened but never asked.
//
// e2e/route_coverage.yml names, for every GET route, the spec that covers it;
// spec/e2e/route_coverage_spec.rb fails when a new route is not listed there.
// A new public page goes in PUBLIC_PAGES below in the same PR.

type Landmark = (page: Page) => Locator;
type PageCheck = { path: string; landmark: Landmark };

const h1 = (text: RegExp): Landmark => (page) => page.getByRole('heading', { level: 1, name: text });
const heading = (text: RegExp): Landmark => (page) => page.getByRole('heading', { name: text }).first();

// Pages a visitor reaches without signing in.
const PUBLIC_PAGES: PageCheck[] = [
  { path: '/', landmark: (page) => page.locator('form[action="/users"]') },
  { path: '/users/sign_in', landmark: (page) => page.locator('form[action="/users/sign_in"]') },
  { path: '/users/sign_up', landmark: (page) => page.locator('form[action="/users"]').first() },
  { path: '/users/password/new', landmark: heading(/forgot your password/i) },
  { path: '/users/confirmation/new', landmark: heading(/resend confirmation instructions/i) },
  { path: '/fishing-spots', landmark: h1(/fishing spot finder/i) },
  { path: '/fishing-spots/map', landmark: h1(/fishing spots map/i) },
  { path: '/fish', landmark: h1(/fish species/i) },
  { path: '/faq', landmark: h1(/fishing faq/i) },
  { path: '/best-times-to-fish', landmark: h1(/best times to fish/i) },
  { path: '/fishing-spot-finder', landmark: h1(/fishing spot finder/i) },
  { path: '/agentic-flow', landmark: h1(/autonomous software team/i) },
  { path: '/blog', landmark: h1(/engineering blog/i) },
  { path: '/terms-and-conditions', landmark: heading(/welcome to spot2fish/i) },
  { path: '/privacy-policy', landmark: heading(/privacy/i) },
  { path: '/email_enroll', landmark: heading(/unsubscribe from emails/i) },
];

// Pages behind sign-in that only read. (/feed, /discover, /spots, /catches,
// /trophies, /profiles and /me/edit are in smoke.spec.ts.)
const MEMBER_PAGES: PageCheck[] = [
  { path: '/spots?tab=public', landmark: (page) => page.getByRole('link', { name: /new spot/i }).first() },
  { path: '/spots/new', landmark: h1(/new spot/i) },
  { path: '/catches/new', landmark: h1(/log a catch/i) },
  { path: '/trips', landmark: (page) => page.getByRole('link', { name: /trip/i }).first() },
  { path: '/trips/new', landmark: h1(/new trip/i) },
  { path: '/menu', landmark: (page) => page.locator('.app-menu') },
  { path: '/users/edit', landmark: heading(/edit your account/i) },
];

async function expectPage(page: Page, path: string, landmark: Landmark): Promise<void> {
  const response = await page.goto(path);
  expect(response?.status(), path).toBe(200);
  // Not redirected somewhere else (sign-in, the landing page, an error page).
  const reached = new URL(page.url());
  expect(reached.pathname + reached.search, path).toBe(path);
  await expect(landmark(page), path).toBeVisible();
}

async function getOk(request: APIRequestContext, path: string): Promise<string> {
  const response = await request.get(path);
  expect(response.status(), path).toBe(200);
  return response.text();
}

test.describe('every public page, as a guest', () => {
  test.use({ storageState: { cookies: [], origins: [] } });

  for (const { path, landmark } of PUBLIC_PAGES) {
    test(`${path} renders`, async ({ page }) => {
      await expectPage(page, path, landmark);
    });
  }

  // S2F-171. Reads the frame's address only: YouTube does not have to answer.
  test('the landing page embeds its video from the no-cookie address', async ({ page }) => {
    await expectPage(page, '/', (p) => p.locator('form[action="/users"]'));
    await expect(page.getByTitle('Spot2Fish demo video')).toHaveAttribute('src', /^https:\/\/www\.youtube-nocookie\.com\/embed\//);
    await expect(page.locator('iframe[src*="//www.youtube.com"]')).toHaveCount(0);
  });

  // Pages whose address depends on the data: reached by the links a visitor
  // (or a crawler) follows from the directory and the species index.
  test('a state hub, a city hub and a spot page render from the directory links', async ({ page }) => {
    await expectPage(page, '/fishing-spots', h1(/fishing spot finder/i));
    const stateHref = await page.locator('a[href^="/fishing-spots/state/"]').first().getAttribute('href');
    expect(stateHref, 'the directory links to at least one state hub').toBeTruthy();
    await expectPage(page, stateHref!, h1(/fishing spots$/i));

    // A state hub lists its cities once a spot there has been geocoded to one.
    const cityLink = page.locator('a[href^="/fishing-spots/city/"]').first();
    if (await cityLink.count()) {
      const cityHref = await cityLink.getAttribute('href');
      await expectPage(page, cityHref!, h1(/fishing spots$/i));
      await page.goBack();
    }

    const spotHref = await page
      .locator('a[href^="/fishing-spots/"]:not([href*="/state/"]):not([href*="/city/"]):not([href$="/map"])')
      .first()
      .getAttribute('href');
    expect(spotHref, 'the hub links to at least one spot').toBeTruthy();
    await expectPage(page, spotHref!, h1(/fishing$/i));
    // S2F-090: bite reports are crew news, never on the public spot page.
    await expect(page.getByText('How was it?')).toHaveCount(0);
    await expect(page.locator('#bite_reports, #own_bite_reports')).toHaveCount(0);
  });

  test('a blog post renders from the blog index', async ({ page }) => {
    await expectPage(page, '/blog', h1(/engineering blog/i));
    const href = await page.locator('.blog-list__title a[href^="/blog/"]').first().getAttribute('href');
    expect(href, 'the blog index links to at least one post').toBeTruthy();
    await expectPage(page, href!, (p) => p.locator('article.blog-post h1'));
    await expect(page.getByRole('heading', { level: 2, name: 'Technical lesson learned' })).toBeVisible();
  });

  test('the career change story leads from the blog index to the 2014 pages, week by week', async ({ page }) => {
    await expectPage(page, '/blog', h1(/engineering blog/i));
    await page.getByRole('link', { name: 'Trader to Developer' }).click();
    await expect(h1(/didn't know how to code/i)(page)).toBeVisible();
    await expect(page).toHaveURL(/\/blog\/career-change$/);
    await page.locator('.career-weeks a').first().click();
    await expect(h1(/week 1/i)(page)).toBeVisible();
    await page.getByRole('link', { name: /^Next: Week 2/ }).click();
    await expect(h1(/week 2.*well now i know/i)(page)).toBeVisible();
  });

  // The blog's styles are a stylesheet of its own. A Turbo visit brings it in
  // and takes it out again without reloading the page.
  test('the blog brings its own stylesheet and drops it on the way out', async ({ page }) => {
    const sheet = page.locator('link[rel="stylesheet"][href*="/blog-"]');
    const sameDocument = page.locator('html[data-same-document="yes"]');
    await page.goto('/faq');
    await expect(sheet).toHaveCount(0);
    await page.waitForFunction(() =>
      (window as unknown as { Turbo?: { session?: { started?: boolean } } }).Turbo?.session?.started === true);
    await page.evaluate(() => { document.documentElement.dataset.sameDocument = 'yes'; });

    await page.locator('footer').getByRole('link', { name: 'Engineering Blog', exact: true }).click();
    await expect(h1(/engineering blog/i)(page)).toBeVisible();
    await expect(sheet).toHaveCount(1);
    await expect(page.locator('.blog-list')).toHaveCSS('list-style-type', 'none');

    await page.locator('.blog-list__title a[href^="/blog/"]').first().click();
    await expect(page.locator('article.blog-post h1')).toBeVisible();
    await expect(sheet).toHaveCount(1);
    await expect(page.locator('.blog-post__footer')).toHaveCSS('border-top-style', 'solid');

    await page.locator('footer.m3-public-footer').getByRole('link', { name: 'FAQ', exact: true }).click();
    await expect(page).toHaveURL(/\/faq$/);
    await expect(sheet).toHaveCount(0);

    // Back restores the post with its styles.
    await page.goBack();
    await expect(page.locator('.blog-post__footer')).toHaveCSS('border-top-style', 'solid');
    await expect(sameDocument, 'every step was a Turbo visit').toHaveCount(1);
  });

  test('the blog index sorts by oldest, most viewed and newest', async ({ page }) => {
    await expectPage(page, '/blog', h1(/engineering blog/i));
    const titles = () => page.locator('.blog-list__title').allTextContents();
    const newest = await titles();
    const sort = page.getByRole('navigation', { name: 'Sort posts' });

    await sort.getByRole('link', { name: 'Oldest' }).click();
    await expect(sort.locator('[aria-current]')).toHaveText('Oldest');
    expect(await titles()).toEqual([...newest].reverse());

    await sort.getByRole('link', { name: 'Most viewed' }).click();
    await expect(sort.locator('[aria-current]')).toHaveText('Most viewed');
    expect((await titles()).sort()).toEqual([...newest].sort());

    await sort.getByRole('link', { name: 'Newest' }).click();
    await expect(sort.locator('[aria-current]')).toHaveText('Newest');
    await expect(page).toHaveURL(/\/blog$/);
    expect(await titles()).toEqual(newest);
  });

  test('the blog sort control fits a phone screen', async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 812 });
    await expectPage(page, '/blog', h1(/engineering blog/i));
    const sort = page.getByRole('navigation', { name: 'Sort posts' });
    await sort.scrollIntoViewIfNeeded();
    for (const name of ['Newest', 'Oldest', 'Most viewed']) {
      await expect(sort.getByRole('link', { name })).toBeInViewport({ ratio: 1 });
    }
  });

  test('a reader finds blog posts by tag and by search', async ({ page }) => {
    await expectPage(page, '/blog', h1(/engineering blog/i));
    const titles = page.locator('.blog-list__title');
    const all = await titles.count();
    const tags = page.getByRole('navigation', { name: 'Filter posts by tag' });

    await tags.getByRole('link', { name: /^Releases/ }).click();
    await expect(tags.locator('[aria-current]')).toContainText('Releases');
    await expect(page).toHaveURL(/tag=releases/);
    expect(await titles.count()).toBeLessThan(all);

    const search = page.getByRole('searchbox', { name: 'Search posts' });
    await search.fill('KEYSTROKES');
    await search.press('Enter');
    await expect(page).toHaveURL(/q=KEYSTROKES/);
    await expect(titles).toHaveText(['Roll back first, debug second']);

    await page.getByRole('link', { name: 'Show all posts' }).click();
    await expect(titles).toHaveCount(all);
    await expect(page).toHaveURL(/\/blog$/);
  });

  // Turbo saves the scroll position only on a scroll event, and swapping the
  // list is not one: Back used to land at the top of the page.
  test('filtering the blog keeps the reader\'s place and the keyboard focus', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await expectPage(page, '/blog', h1(/engineering blog/i));
    const releases = page.getByRole('navigation', { name: 'Filter posts by tag' }).getByRole('link', { name: /^Releases/ });
    await releases.scrollIntoViewIfNeeded();
    await releases.focus();
    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(/tag=releases/);
    await expect(releases).toBeFocused();
    await expect(page.locator('[data-blog-list-target="status"]')).toHaveText(/tagged Releases, sorted by Newest/);

    const place = await page.evaluate(() => window.scrollY);
    expect(place).toBeGreaterThan(200);
    // Clicked by script: Playwright's own click would scroll first.
    await page.locator('.blog-list__title a[href^="/blog/"]').first().evaluate((link: HTMLElement) => link.click());
    await expect(page.locator('article.blog-post h1')).toBeVisible();
    await page.goBack();
    await expect(page.locator('.blog-list')).toBeVisible();
    await expect.poll(async () => Math.abs((await page.evaluate(() => window.scrollY)) - place)).toBeLessThan(5);
  });

  // The post's own scroll event (to its top) arrives a frame after it renders.
  // Back before that used to save the post's 0 as the list's place. Going Back
  // from the post's turbo:load lands in that gap every time.
  test('going back the moment a post opens keeps the reader\'s place in the blog list', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await expectPage(page, '/blog', h1(/engineering blog/i));
    const releases = page.getByRole('navigation', { name: 'Filter posts by tag' }).getByRole('link', { name: /^Releases/ });
    await releases.scrollIntoViewIfNeeded();
    await releases.focus();
    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(/tag=releases/);
    await expect(page.locator('[data-blog-list-target="status"]')).toHaveText(/tagged Releases, sorted by Newest/);

    const place = await page.evaluate(() => window.scrollY);
    expect(place).toBeGreaterThan(200);
    // Settles once the list is back: its turbo:load follows the post's.
    const opened = await page.evaluate(() => new Promise<string>((resolve) => {
      let post = '';
      document.addEventListener('turbo:load', () => {
        post = window.location.pathname;
        document.addEventListener('turbo:load', () => resolve(post), { once: true });
        window.history.back();
      }, { once: true });
      // Clicked by script: Playwright's own click would scroll first.
      document.querySelector<HTMLElement>('.blog-list__title a[href^="/blog/"]')!.click();
    }));
    expect(opened).toMatch(/^\/blog\/[a-z0-9-]+$/);
    await expect(page).toHaveURL(/tag=releases/);
    await expect(page.locator('.blog-list')).toBeVisible();
    await expect.poll(async () => Math.abs((await page.evaluate(() => window.scrollY)) - place)).toBeLessThan(5);
  });

  test('a reader follows a learning path from the blog index', async ({ page }) => {
    await expectPage(page, '/blog', h1(/engineering blog/i));
    const card = page.locator('.blog-path-card a').first();
    const name = (await card.textContent())!.trim();
    await page.getByRole('link', { name: `more... about ${name}` }).click();
    await expect(page).toHaveURL(/\/blog\/paths\/[a-z0-9-]+$/);
    await expect(h1(/./)(page)).toHaveText(name);

    const steps = page.locator('.blog-steps a');
    const second = (await steps.nth(1).textContent())!.trim();
    await steps.first().click();
    await expect(page.locator('article.blog-post h1')).toBeVisible();
    await page.locator('.blog-next').getByRole('link', { name: second }).first().click();
    await expect(page.locator('article.blog-post h1')).toHaveText(second);
  });

  test('the blog lists the agentic flow page and ends a learning path with it', async ({ page }) => {
    await expectPage(page, '/blog', h1(/engineering blog/i));
    await page.locator('.blog-list__title a[href="/agentic-flow"]').click();
    await expect(page).toHaveURL(/\/agentic-flow$/);
    await expect(h1(/autonomous software team/i)(page)).toBeVisible();

    await expectPage(page, '/blog/paths/run-a-team-of-ai-agents', h1(/run a team of ai agents/i));
    await expect(page.locator('.blog-steps a').last()).toHaveAttribute('href', '/agentic-flow');
  });

  test('the blog finder fits a phone screen', async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 812 });
    await expectPage(page, '/blog', h1(/engineering blog/i));
    const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    expect(overflow).toBeLessThanOrEqual(0);
  });

  test('a species page renders from the species index', async ({ page }) => {
    await expectPage(page, '/fish', h1(/fish species/i));
    const href = await page.locator('a[href^="/fish/"]').first().getAttribute('href');
    expect(href, 'the species index links to at least one species').toBeTruthy();
    await expectPage(page, href!, h1(/how to catch/i));
  });

  // S2F-086. Behind winter_species_content: on in the CI e2e job (test env),
  // off for guests in production until the flag reaches `on`. Booted locally
  // the section must be there and complete; against a deployed app it may be
  // absent, but then nothing of it may leak (no #winter anchor, no ice notice),
  // and if present it must be complete.
  test('a species page shows its winter section', async ({ page }) => {
    await expectPage(page, '/fish/walleye', h1(/how to catch walleye/i));
    const section = page.locator('section#winter');
    const iceNotice = page.getByText(/does not report or judge ice conditions/);
    const present = (await section.count()) > 0;

    expect(present || !bootedLocally, 'the flag is on in the CI e2e job: no winter section is a failure there').toBe(true);

    if (!present) {
      await expect(page.locator('#winter')).toHaveCount(0);
      await expect(iceNotice).toHaveCount(0);
      await expect(page.getByRole('heading', { name: 'In winter and through the ice' })).toHaveCount(0);
      return;
    }

    await expect(section).toHaveCount(1);
    await expect(section.getByRole('heading', { level: 2, name: 'In winter and through the ice' })).toBeVisible();
    await expect(section.locator('p').first()).toHaveText(/walleye/i);
    await expect(section.getByText(/does not report or judge ice conditions/)).toBeVisible();
    await page.goto('/fish/walleye#winter');
    await expect(section).toBeInViewport();
  });

  // S2F-087. The best-times page's "Fishing this winter?" line, behind the same
  // flag: present in the CI e2e job, where it must link Walleye to the winter
  // section of its species page; against a deployed app with the flag off for
  // guests it must be absent, with no #winter link left behind.
  test("the best-times page links to a species' winter tips", async ({ page }) => {
    await expectPage(page, '/best-times-to-fish', h1(/best times to fish/i));
    const line = page.locator('p', { hasText: 'Fishing this winter?' });
    const present = (await line.count()) > 0;

    expect(present || !bootedLocally, 'the flag is on in the CI e2e job: no winter line is a failure there').toBe(true);

    if (!present) {
      await expect(page.locator('a[href*="#winter"]')).toHaveCount(0);
      return;
    }

    await expect(line).toHaveCount(1);
    await expect(line).toContainText('Read our cold-water and ice tips for');
    const walleye = line.getByRole('link', { name: 'Walleye', exact: true });
    await expect(walleye).toHaveAttribute('href', '/fish/walleye#winter');
    await walleye.click();
    await expect(page).toHaveURL(/\/fish\/walleye#winter$/);
    await expect(page.getByRole('heading', { level: 2, name: 'In winter and through the ice' })).toBeVisible();
    await expect(page.locator('section#winter')).toBeInViewport();
  });

  // S2F-088. Same flag and same rule as above, for a cold_water species: the
  // open-water heading, never the ice one, and the same fixed ice notice.
  test('a cold-water species page shows its winter section', async ({ page }) => {
    await expectPage(page, '/fish/largemouth-bass', h1(/how to catch largemouth bass/i));
    const section = page.locator('section#winter');
    const iceNotice = page.getByText(/does not report or judge ice conditions/);
    const present = (await section.count()) > 0;

    expect(present || !bootedLocally, 'the flag is on in the CI e2e job: no winter section is a failure there').toBe(true);

    if (!present) {
      await expect(page.locator('#winter')).toHaveCount(0);
      await expect(iceNotice).toHaveCount(0);
      await expect(page.getByRole('heading', { name: 'In winter and cold water' })).toHaveCount(0);
      return;
    }

    await expect(section).toHaveCount(1);
    await expect(section.getByRole('heading', { level: 2, name: 'In winter and cold water' })).toBeVisible();
    await expect(section.getByRole('heading', { name: 'In winter and through the ice' })).toHaveCount(0);
    await expect(section.locator('p').first()).toHaveText(/largemouth/i);
    await expect(section.getByText(/does not report or judge ice conditions/)).toBeVisible();
  });

  test.describe('Skipper', () => {
    test.use({ guard: { allowSkipperPage: true } });

    test('a guest can open Skipper, and no prompt is sent', async ({ page }) => {
      await expectPage(page, '/ai/fishing_guide', (p) => p.locator('textarea, input[type="text"]').first());
    });
  });

  // What crawlers and the iOS app read.
  test('sitemap, robots, map data and the iOS app files are served', async ({ request }) => {
    expect(await getOk(request, '/sitemap.xml')).toContain('<urlset');
    expect(await getOk(request, '/robots.txt')).toMatch(/^Sitemap:/m);
    expect(Array.isArray(JSON.parse(await getOk(request, '/fishing-spots/map_data')))).toBe(true);
    expect(JSON.parse(await getOk(request, '/configurations/ios_v1'))).toHaveProperty('rules');
    expect(JSON.parse(await getOk(request, '/.well-known/apple-app-site-association'))).toHaveProperty('applinks');
    expect(JSON.parse(await getOk(request, '/up/revision'))).toHaveProperty('revision');
  });

  // A real link carries a signed token only a mail has; a made-up one must get
  // the explanation page, never an error (and GET never writes).
  test('the unsubscribe page refuses a link that is not valid', async ({ page }) => {
    const response = await page.goto('/unsubscribe?token=not-a-valid-link');
    expect(response?.status()).toBe(404);
    await expect(heading(/this unsubscribe link isn.t valid/i)(page)).toBeVisible();
  });

  // S2F-160. A shared catch link that does not work answers one 404 page that
  // says nothing about why, and crawlers and caches are told to forget it.
  test('a shared-catch link that is not valid is a 404 page', async ({ page }) => {
    const response = await page.goto('/c/not-a-valid-link');
    expect(response?.status()).toBe(404);
    expect(response?.headers()['x-robots-tag']).toBe('noindex, noarchive');
    expect(response?.headers()['cache-control']).toContain('no-store');
    expect(response?.headers()['referrer-policy']).toBe('strict-origin');
    await expect(h1(/couldn.t find that page/i)(page)).toBeVisible();
    await expect(page.locator('script[src*="googletagmanager"], script[src*="plausible"]')).toHaveCount(0);
  });

  // S2F-161. The photo behind such a link: an empty 404, with the same headers.
  test('the photo of a shared-catch link that is not valid is an empty 404', async ({ request }) => {
    const response = await request.get('/c/not-a-valid-link/photo');
    expect(response.status()).toBe(404);
    expect(response.headers()['x-robots-tag']).toBe('noindex, noarchive');
    expect(response.headers()['cache-control']).toContain('no-store');
    expect(response.headers()['referrer-policy']).toBe('strict-origin');
    expect(await response.text()).toBe('');
  });

  test('an address that does not exist is a 404, not an error', async ({ request }) => {
    expect((await request.get('/fishing-spots/no-such-spot-e2e')).status()).toBe(404);
    expect((await request.get('/fish/no-such-fish-e2e')).status()).toBe(404);
  });
});

// S2F-170. The privacy policy says analytics is not loaded for a browser that
// sends Do Not Track or Global Privacy Control. CI renders no analytics tag, so
// there the first test can only pass: it proves the rule on the live site, in
// the post-deploy gate. The tags themselves are in
// spec/requests/analytics_signal_spec.rb.
const ANALYTICS_HOSTS = /(^|\.)(googletagmanager\.com|google-analytics\.com|plausible\.io)$/;

async function expectNoAnalytics(page: Page, header: string, paths: string[]): Promise<void> {
  const requested: string[] = [];
  page.on('request', (request) => {
    const { hostname } = new URL(request.url());
    if (ANALYTICS_HOSTS.test(hostname)) requested.push(`${hostname} from ${page.url()}`);
  });
  await page.setExtraHTTPHeaders({ [header]: '1' });

  for (const path of paths) {
    await page.goto(path);
    // The server saw the signal: without this the empty list means nothing.
    await expect(page.locator('meta[name="privacy-signal"]'), path).toHaveAttribute('content', 'on');
    expect(await page.evaluate(() => 'gtag' in window || 'plausible' in window), path).toBe(false);
  }
  expect(requested).toEqual([]);
}

for (const header of ['DNT', 'Sec-GPC']) {
  test(`a browser that asks not to be tracked requests no analytics (${header}, signed in)`, async ({ page }) => {
    await expectNoAnalytics(page, header, ['/trips', '/faq']);
  });
}

test.describe('the privacy signals, as a guest', () => {
  test.use({ storageState: { cookies: [], origins: [] } });

  for (const header of ['DNT', 'Sec-GPC']) {
    test(`a browser that asks not to be tracked requests no analytics (${header}, guest)`, async ({ page }) => {
      await expectNoAnalytics(page, header, ['/', '/faq', '/fishing-spots/no-such-spot-e2e', '/users/sign_in']);
    });
  }

  test('switching the privacy signal on reloads the next page once', async ({ page }) => {
    // A page shows before its deferred bundle runs, and a link followed before
    // Turbo has started is an ordinary page load: mark only once it has (S2F-174).
    const mark = async () => {
      await page.waitForFunction(() =>
        (window as unknown as { Turbo?: { session?: { started?: boolean } } }).Turbo?.session?.started === true);
      await page.evaluate(() => { document.documentElement.dataset.sameDocument = 'yes'; });
    };
    const marked = page.locator('html[data-same-document="yes"]');
    const follow = async (name: string, path: string, landmark: Landmark) => {
      await page.locator('footer').getByRole('link', { name, exact: true }).click();
      await expect(page).toHaveURL(path);
      await expect(landmark(page)).toBeVisible();
    };

    await page.goto('/faq');
    await mark();
    // Control: with nothing changed, a link is a Turbo visit in the same document.
    await follow('Engineering Blog', '/blog', h1(/engineering blog/i));
    await expect(marked).toHaveCount(1);

    // The bundle arrives late for the reloaded page, as it can on the live site.
    await page.route(/\/assets\/application-[^/]*\.js$/, async (route) => {
      // sleep-ok: late scripts are the condition under test
      await new Promise((resolve) => { setTimeout(resolve, 1000); });
      await route.fallback();
    });
    await page.setExtraHTTPHeaders({ DNT: '1' });
    await follow('Fishing Spot Finder', '/fishing-spot-finder', h1(/fishing spot finder/i));
    await expect(marked).toHaveCount(0);

    await mark();
    // The landing page has another layout: still an ordinary visit.
    await page.locator('header').getByRole('link', { name: 'Get started', exact: true }).click();
    await expect(page).toHaveURL('/');
    await expect(page.locator('form[action="/users"]')).toBeVisible();
    await expect(marked).toHaveCount(1);
  });
});

test.describe('every read-only member page, as the smoke account', () => {
  for (const { path, landmark } of MEMBER_PAGES) {
    test(`${path} renders`, async ({ page }) => {
      await expectPage(page, path, landmark);
    });
  }

  test('the own profile and its followers and following lists render from the menu', async ({ page }) => {
    await expectPage(page, '/menu', (p) => p.locator('.app-menu'));
    const href = await page.locator('.app-menu a[href^="/profiles/"]').first().getAttribute('href');
    expect(href, 'the menu links to the own profile').toMatch(/^\/profiles\/\d+$/);
    await expectPage(page, href!, (p) => p.getByRole('heading', { level: 1 }).first());
    await expectPage(page, `${href}/followers`, h1(/followers/i));
    await expectPage(page, `${href}/following`, h1(/following/i));
  });

  test('admin pages are refused to a member', async ({ page }) => {
    const response = await page.goto('/admin');
    expect(new URL(page.url()).pathname).not.toMatch(/^\/admin/);
    expect(response?.status()).toBeLessThan(500);
  });
});
