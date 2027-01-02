import { expect, type Browser, type BrowserContext, type Page, type TestInfo } from '@playwright/test';
import fs from 'node:fs';
import path from 'node:path';
import { backdoor, newVisitor, runId, seedAnglers, signIn, type Angler } from './journey';

// Shared by the gates in e2e/gates/: a fixed world of content
// (e2e/support/backdoor/showcase.rb) and the list of pages the journeys visit.

type Session = Awaited<ReturnType<BrowserContext['storageState']>>;

export type World = {
  me: Angler; crew: Angler; admin: Angler;
  // Signed-in sessions, made once: every gate that needs the angler or the
  // admin starts from these cookies instead of signing in again (the sign-in
  // form is throttled per account, and dozens of sign-ins would trip it).
  sessions: { angler: Session; admin: Session };
  // Epoch seconds at which the world was complete. Given to the feed as its
  // pool anchor (:at), it keeps content that other tests add later out of a
  // measured page.
  anchor: number;
  fish_slug: string | null; public_spot: { id: number; slug: string };
  my_spot_id: number; my_catch_id: number; trip_id: number; post_id: number; trophy_id: number | null;
};

// One world serves every gate in a run: the gates only read it, and each extra
// copy would put more public posts and spots in front of the journeys that
// share this database. The first test to ask builds it; the others (in other
// worker processes) wait for the file it leaves. e2e/global-setup.ts removes
// the file, so every run starts with a world of its own.
export const WORLD_FILE = path.resolve(__dirname, '..', '..', 'tmp', 'e2e-gates-world.json');

export async function seedWorld(browser: Browser, testInfo: TestInfo): Promise<World> {
  fs.mkdirSync(path.dirname(WORLD_FILE), { recursive: true });
  let builder = false;
  try {
    fs.closeSync(fs.openSync(`${WORLD_FILE}.lock`, 'wx'));
    builder = true;
  } catch { /* another worker is building it */ }

  if (builder) {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'me', follows: ['crew'] }, { key: 'crew' }, { key: 'admin', admin: true }]);
    const made = await backdoor<Omit<World, 'me' | 'crew' | 'admin' | 'sessions' | 'anchor'>>('showcase', { run, me_id: anglers.me.id, crew_id: anglers.crew.id });
    const sessions = { angler: await session(browser, anglers.me), admin: await session(browser, anglers.admin) };
    const world: World = { me: anglers.me, crew: anglers.crew, admin: anglers.admin, sessions, anchor: Math.floor(Date.now() / 1000), ...made };
    fs.writeFileSync(`${WORLD_FILE}.partial`, JSON.stringify(world));
    fs.renameSync(`${WORLD_FILE}.partial`, WORLD_FILE);
    return world;
  }
  await expect.poll(() => fs.existsSync(WORLD_FILE), { message: 'the gates world is built', timeout: 60_000 }).toBe(true);
  return JSON.parse(fs.readFileSync(WORLD_FILE, 'utf8')) as World;
}

async function session(browser: Browser, angler: Angler): Promise<Session> {
  const context = await newVisitor(browser);
  await signIn(await context.newPage(), angler.email);
  const state = await context.storageState();
  await context.close();
  return state;
}

export type Role = 'visitor' | 'angler' | 'admin';
export type GatePage = { name: string; path: string };

// Every page the journeys walk, by who can open it.
export function pagesFor(role: Role, world: World): GatePage[] {
  if (role === 'visitor') {
    return [
      { name: 'landing (sign-up)', path: '/' },
      { name: 'landing (log-in tab)', path: '/?auth=login' },
      { name: 'sign-in', path: '/users/sign_in' },
      { name: 'forgot password', path: '/users/password/new' },
      { name: 'public spots index', path: '/fishing-spots' },
      { name: 'public spot', path: `/fishing-spots/${world.public_spot.slug}` },
      { name: 'public spots by state', path: '/fishing-spots/state/florida' },
      { name: 'public spots map', path: '/fishing-spots/map' },
      { name: 'species index', path: '/fish' },
      ...(world.fish_slug ? [{ name: 'species page', path: `/fish/${world.fish_slug}` }] : []),
      { name: 'FAQ', path: '/faq' },
      { name: 'agentic flow', path: '/agentic-flow' },
      { name: 'spot finder', path: '/fishing-spot-finder' },
      { name: 'best times to fish', path: '/best-times-to-fish' },
      { name: 'Skipper (guest)', path: '/ai/fishing_guide' },
    ];
  }
  if (role === 'admin') {
    return [
      { name: 'admin dashboard', path: '/admin' },
      { name: 'admin reports queue', path: '/admin/reports' },
      { name: 'admin AI usage', path: '/admin/ai_usage' },
      { name: 'admin engagement', path: '/admin/engagement' },
    ];
  }
  return [
    { name: 'feed', path: '/feed' },
    { name: 'feed: posts', path: '/feed?type=posts' },
    { name: 'discover', path: '/discover' },
    { name: 'spots index', path: '/spots' },
    { name: 'spots index: public tab', path: '/spots?tab=public' },
    { name: 'spot', path: `/spots/${world.my_spot_id}` },
    { name: 'new spot', path: '/spots/new' },
    { name: 'edit spot', path: `/spots/${world.my_spot_id}/edit` },
    { name: 'trips', path: '/trips' },
    { name: 'trip', path: `/trips/${world.trip_id}` },
    { name: 'new trip', path: '/trips/new' },
    { name: 'logbook', path: '/catches' },
    { name: 'catch', path: `/catches/${world.my_catch_id}` },
    { name: 'new catch', path: '/catches/new' },
    { name: 'season review', path: `/logbook/${new Date().getUTCFullYear()}` },
    { name: 'my baits', path: '/logbook/baits' },
    { name: 'trophy case', path: '/trophies' },
    ...(world.trophy_id ? [{ name: 'trophy', path: `/trophies/${world.trophy_id}` }] : []),
    { name: 'post', path: `/posts/${world.post_id}` },
    { name: 'anglers directory', path: '/profiles' },
    { name: 'profile (another angler)', path: `/profiles/${world.crew.id}` },
    { name: 'profile (own)', path: `/profiles/${world.me.id}` },
    { name: 'edit profile', path: '/me/edit' },
    { name: 'account settings', path: '/users/edit' },
    { name: 'menu', path: '/menu' },
    { name: 'Skipper', path: '/ai/fishing_guide' },
  ];
}

export const ROLES: Role[] = ['visitor', 'angler', 'admin'];

// One page in a browser of its own, signed in as the role asks. `theme` is
// what the visitor chose with the app bar's toggle (stored, applied pre-paint).
export async function openAs(browser: Browser, role: Role, world: World, theme?: 'light' | 'dark'): Promise<Page> {
  const context = await newVisitor(browser);
  if (role !== 'visitor') await context.addCookies(world.sessions[role].cookies);
  if (theme) await context.addInitScript((value) => localStorage.setItem('theme', value), theme);
  return context.newPage();
}

// Opens a page and waits until it has settled the way a person sees it: the
// Material components are upgraded, fonts are in, charts are drawn, and the
// busy spinner is gone.
export async function visit(page: Page, path: string): Promise<void> {
  const response = await page.goto(path);
  expect(response?.status(), `GET ${path}`).toBe(200);
  // Chartkick paints a grey "Loading..." into each chart box until it draws.
  await page.waitForFunction(() => document.fonts.status === 'loaded'
    && document.querySelectorAll(':not(:defined)').length === 0
    && ![...document.querySelectorAll('[id^="chart-"]')].some((chart) => chart.textContent?.trim() === 'Loading...'));
  await expect(page.locator('#spinner.show')).toHaveCount(0);
}
