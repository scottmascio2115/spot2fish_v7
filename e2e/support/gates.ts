import { expect, type Browser, type Page, type TestInfo } from '@playwright/test';
import { backdoor, newVisitor, runId, seedAnglers, signIn, type Angler } from './journey';

// Shared by the gates in e2e/gates/: a fixed world of content
// (e2e/support/backdoor/showcase.rb) and the list of pages the journeys visit.

export type World = {
  me: Angler; crew: Angler; admin: Angler;
  fish_slug: string | null; public_spot: { id: number; slug: string };
  my_spot_id: number; my_catch_id: number; trip_id: number; post_id: number; trophy_id: number | null;
};

export async function seedWorld(testInfo: TestInfo): Promise<World> {
  const run = runId(testInfo);
  const { anglers } = await seedAnglers(run, [{ key: 'me', follows: ['crew'] }, { key: 'crew' }, { key: 'admin', admin: true }]);
  const made = await backdoor<Omit<World, 'me' | 'crew' | 'admin'>>('showcase', { run, me_id: anglers.me.id, crew_id: anglers.crew.id });
  return { me: anglers.me, crew: anglers.crew, admin: anglers.admin, ...made };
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
  if (theme) await context.addInitScript((value) => localStorage.setItem('theme', value), theme);
  const page = await context.newPage();
  if (role !== 'visitor') await signIn(page, role === 'admin' ? world.admin.email : world.me.email);
  return page;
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
