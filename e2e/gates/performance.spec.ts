import { test, expect, type Page } from '@playwright/test';
import { openAs, seedWorld, type Role, type World } from '../support/gates';

// Per-page performance budgets, measured on the CI-booted app with a cold
// browser cache, at both viewports (the two `gates-*` projects):
//
//   requests   requests the page makes to the app (document, bundles, fonts,
//              images, frames, fetches) before it settles
//   weight     bytes the app transfers for the page, NOT counting the JS/CSS
//              bundles: those have their own gzip budgets (bundle_budget.spec.ts)
//              and this boot serves them unminified and uncompressed
//   hosts      every other host the page reaches for must be on the page's list
//   server     the document's server time (X-Runtime), best of three loads, so
//              one slow moment on a shared runner does not fail the build
//   queries    SQL statements for the document, worst of three loads
//              (X-E2E-Queries, e2e/support/request_stats.rb)
//
// The suite already raises on N+1 queries (prosopite, RSpec); the query budget
// is the ceiling that stops a page creeping up one "just one more lookup" at a
// time. The content is the fixed world of e2e/support/backdoor/showcase.rb.
//
// Budgets sit a little above what the page needs today. When one fails, the
// message says by how much; find what was added before raising the number.
type Budget = {
  name: string; role: Role; path: (world: World) => string;
  requests: number; weightKb: number; serverMs: number; queries?: number; hosts: string[];
};

const OSM = 'tile.openstreetmap.org';
const VIDEO = ['www.youtube-nocookie.com', 'i.ytimg.com'];

// A fresh feed load shuffles with a random seed, so which cards (and so which
// avatars, photos, maps and video thumbnails) land on the first page changed
// from run to run, and the request count with it: 7 to 15 for the same code.
// The feed is a pure function of (seed, anchor, pool), and pagination already
// passes both in the URL, so the measured page pins them.
const FEED_SEED = 20261212;

const BUDGETS: Budget[] = [
  { name: 'feed', role: 'angler', path: (world) => `/feed?seed=${FEED_SEED}&at=${world.anchor}`, requests: 9, weightKb: 260, serverMs: 1200, queries: 66, hosts: [OSM, ...VIDEO] },
  { name: 'discover', role: 'angler', path: () => '/discover', requests: 9, weightKb: 250, serverMs: 900, queries: 31, hosts: [OSM] },
  { name: 'spots index', role: 'angler', path: () => '/spots', requests: 9, weightKb: 120, serverMs: 500, queries: 15, hosts: [OSM, 'maps.googleapis.com'] },
  { name: 'public spot', role: 'visitor', path: (world) => `/fishing-spots/${world.public_spot.slug}`, requests: 8, weightKb: 110, serverMs: 400, queries: 8, hosts: [OSM] },
  { name: 'landing', role: 'visitor', path: () => '/', requests: 9, weightKb: 130, serverMs: 300, hosts: [OSM, 'www.youtube-nocookie.com'] },
  { name: 'sign-in', role: 'visitor', path: () => '/users/sign_in', requests: 9, weightKb: 110, serverMs: 300, hosts: [] },
];

const BUNDLE = /\/assets\/(application|abraham|admin|frame_missing)-[0-9a-f]+\.(js|css)(\.map)?$/;

// Photos that anglers uploaded. They are lazy-loaded, two requests each (a
// signed redirect, then the file), and how many sit near the top of a feed
// depends on which cards the shuffle put there: 0 to 4 in the same world. A
// budget that had to allow for the most would hide two or three new requests
// in the page itself, so the page is counted without them.
const UPLOAD = /^\/rails\/active_storage\//;

type Measurement = { requests: number; weightKb: number; serverMs: number; queries: number; hosts: string[] };

async function measure(page: Page, origin: string, path: string): Promise<Measurement> {
  const local: Promise<number>[] = [];
  const hosts = new Set<string>();
  page.on('request', (request) => {
    const url = new URL(request.url());
    if (!/^https?:$/.test(url.protocol)) return;
    if (url.origin !== origin) { hosts.add(url.host); return; }
    if (UPLOAD.test(url.pathname)) return;
    local.push(request.response().then(async (response) => {
      if (!response || BUNDLE.test(url.pathname)) return 0;
      const sizes = await request.sizes().catch(() => null);
      return sizes ? sizes.responseBodySize : 0;
    }).catch(() => 0));
  });

  const server: number[] = [];
  const queries: number[] = [];
  const load = async () => {
    const response = await page.goto(path, { waitUntil: 'load' });
    expect(response?.status(), `GET ${path}`).toBe(200);
    const headers = response!.headers();
    server.push(Math.round(Number(headers['x-runtime']) * 1000));
    queries.push(Number(headers['x-e2e-queries']));
    // Let lazy frames, fonts and deferred fetches finish.
    await page.waitForLoadState('networkidle');
  };

  await load();
  const requests = local.length;
  const weight = (await Promise.all(local)).reduce((sum, bytes) => sum + bytes, 0);
  await load();
  await load();

  expect(queries.every(Number.isFinite), 'the boot reports X-E2E-Queries').toBe(true);
  return { requests, weightKb: Math.round(weight / 1000), serverMs: Math.min(...server), queries: Math.max(...queries), hosts: [...hosts].sort() };
}

test.describe.configure({ mode: 'parallel' });

for (const budget of BUDGETS) {
  test(`${budget.name} stays within its performance budget`, async ({ browser }, testInfo) => {
    const world = await seedWorld(browser, testInfo);
    // Sign-in happens in a first tab; the page is measured in a fresh one, with
    // the browser cache emptied, so nothing of the sign-in pages is counted.
    const context = (await openAs(browser, budget.role, world)).context();
    const page = await context.newPage();
    await (await context.newCDPSession(page)).send('Network.clearBrowserCache');
    const path = budget.path(world);

    const measured = await measure(page, new URL(testInfo.project.use.baseURL!).origin, path);
    console.log(`[budget] ${testInfo.project.name} ${budget.name}: ${JSON.stringify(measured)}`);

    const over = (label: string, value: number, limit: number, unit: string) =>
      `${budget.name} (${path}): ${label} ${value}${unit} is over the budget of ${limit}${unit}`;
    expect.soft(measured.requests, over('requests', measured.requests, budget.requests, '')).toBeLessThanOrEqual(budget.requests);
    expect.soft(measured.weightKb, over('page weight', measured.weightKb, budget.weightKb, ' kB')).toBeLessThanOrEqual(budget.weightKb);
    expect.soft(measured.serverMs, over('server time', measured.serverMs, budget.serverMs, ' ms')).toBeLessThanOrEqual(budget.serverMs);
    if (budget.queries !== undefined) {
      expect.soft(measured.queries, over('SQL queries', measured.queries, budget.queries, '')).toBeLessThanOrEqual(budget.queries);
    }
    const unexpected = measured.hosts.filter((host) => !budget.hosts.some((allowed) => host === allowed || host.endsWith(`.${allowed}`)));
    expect.soft(unexpected, `${budget.name} (${path}): requests to hosts that are not on this page's list`).toEqual([]);
    await context.close();
  });
}
