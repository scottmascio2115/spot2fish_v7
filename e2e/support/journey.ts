import { expect, type Browser, type BrowserContext, type Page, type TestInfo } from '@playwright/test';
import { createHash, randomInt } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

// Shared plumbing for e2e/journeys.spec.ts: per-journey anglers, sign-in, the
// local stub server's records, and image fixtures built in memory.

const BACKDOOR = `http://127.0.0.1:${process.env.E2E_BACKDOOR_PORT || 4011}`;
const STUBS = `http://127.0.0.1:${process.env.E2E_STUB_PORT || 4010}`;

export const PASSWORD = 'journey-Passw0rd!';
export const UNSAFE_MARKER = 'E2E-UNSAFE-PHOTO';

export type Angler = { id: number; email: string; name: string };
export type Seed = { anglers: Record<string, Angler>; fish?: { id: number; name: string; slug: string | null } };
type AnglerSpec = { key: string; admin?: boolean; tour?: boolean; follows?: string[] };

// Runs one command of e2e/support/backdoor.rb (a local process Playwright
// starts next to the stub server) and returns its JSON answer.
export async function backdoor<T = Record<string, unknown>>(command: string, payload: object = {}): Promise<T> {
  const response = await fetch(`${BACKDOOR}/${command}`, { method: 'POST', body: JSON.stringify(payload) });
  const answer = await response.json();
  if (!response.ok) throw new Error(`backdoor ${command} failed: ${JSON.stringify(answer)}`);
  return answer as T;
}

// Unique per test, per project and per retry, so nothing a journey makes can
// meet what another run left in the database.
export function runId(testInfo: TestInfo): string {
  const viewport = testInfo.project.name.includes('mobile') ? 2 : 1;
  return `${viewport}${testInfo.retry}${Date.now() % 1_000_000_000}${randomInt(100, 999)}`;
}

export function seedAnglers(run: string, anglers: AnglerSpec[], options: { fish?: boolean } = {}): Promise<Seed> {
  return backdoor<Seed>('anglers', { run, password: PASSWORD, anglers, fish: options.fish === true });
}

export function isMobile(testInfo: TestInfo): boolean {
  return testInfo.project.name.includes('mobile');
}

// The journeys are about this app, so the browser only talks to it. Two kinds
// of request would otherwise leave the machine from every page:
//   * Google Fonts (the render-blocking icon font). Every journey opens several
//     fresh browser contexts, none with a cache, so the suite would fetch the
//     same files hundreds of times and stall whenever one fetch hangs. Each
//     file is fetched once per run and replayed from tmp/e2e-font-cache.
//   * Everything else third-party (map tiles, the Google Maps script, video
//     embeds). Nothing here asserts on them; they are refused, so a slow CDN
//     cannot hold a page's load event.
const FONT_CACHE = path.resolve(__dirname, '..', '..', 'tmp', 'e2e-font-cache');
const FONT_HOSTS = /^https:\/\/fonts\.(googleapis|gstatic)\.com\//;
const LOCAL_HOSTS = /^(https?|wss?):\/\/(127\.0\.0\.1|localhost)[:/]/;

async function cachedFont(url: string, userAgent: string): Promise<{ type: string; body: Buffer } | null> {
  // Google picks the font format from the user agent, so it is part of the key.
  const file = path.join(FONT_CACHE, createHash('sha256').update(`${userAgent}\n${url}`).digest('hex'));
  if (!fs.existsSync(`${file}.type`)) {
    // One failed fetch is remembered for a minute, so an unreachable font host
    // costs the run one short wait instead of one per page.
    const missed = fs.existsSync(`${file}.miss`) && Date.now() - fs.statSync(`${file}.miss`).mtimeMs < 60_000;
    if (missed) return null;
    fs.mkdirSync(FONT_CACHE, { recursive: true });
    const response = await fetch(url, { headers: { 'User-Agent': userAgent }, signal: AbortSignal.timeout(8_000) })
      .catch(() => null);
    if (!response?.ok) {
      fs.writeFileSync(`${file}.miss`, '');
      return null;
    }
    const partial = `${file}.${process.pid}.${randomInt(1_000_000)}`;
    fs.writeFileSync(partial, Buffer.from(await response.arrayBuffer()));
    fs.renameSync(partial, file);
    fs.writeFileSync(`${file}.type`, response.headers.get('content-type') ?? 'application/octet-stream');
  }
  return { type: fs.readFileSync(`${file}.type`, 'utf8'), body: fs.readFileSync(file) };
}

async function keepTrafficLocal(context: BrowserContext): Promise<void> {
  await context.route((url) => !LOCAL_HOSTS.test(url.href), async (route) => {
    const request = route.request();
    if (!FONT_HOSTS.test(request.url())) return route.abort();
    const font = await cachedFont(request.url(), request.headers()['user-agent'] ?? '').catch(() => null);
    if (!font) return route.abort();
    return route.fulfill({ status: 200, contentType: font.type, body: font.body,
      headers: { 'Access-Control-Allow-Origin': '*', 'Cache-Control': 'public, max-age=86400' } });
  });
}

// A browser of its own for one angler (or one signed-out visitor). Each gets a
// distinct client address: Rack::Attack throttles per IP for real in this boot,
// and every journey would otherwise share 127.0.0.1's allowance.
export async function newVisitor(browser: Browser): Promise<BrowserContext> {
  const address = `198.${randomInt(18, 20)}.${randomInt(1, 255)}.${randomInt(1, 255)}`;
  const context = await browser.newContext({
    storageState: { cookies: [], origins: [] },
    extraHTTPHeaders: { 'X-Forwarded-For': address },
  });
  await keepTrafficLocal(context);
  return context;
}

// @material/web fields are form-associated custom elements: focus the host and
// type, as a person does, so the value reaches the form.
export async function typeInto(page: Page, selector: string, text: string): Promise<void> {
  const field = page.locator(selector);
  await field.click();
  await field.pressSequentially(text);
}

// Replaces whatever a Material field holds (edit forms arrive pre-filled).
export async function retype(page: Page, selector: string, text: string): Promise<void> {
  const field = page.locator(selector);
  await field.click();
  await page.keyboard.press('ControlOrMeta+a');
  await page.keyboard.press('Delete');
  await field.pressSequentially(text);
}

export async function submitSignIn(page: Page, email: string, password: string): Promise<void> {
  await page.goto('/users/sign_in');
  await typeInto(page, '#user_email', email);
  await typeInto(page, '#user_password', password);
  await page.locator('md-filled-button[type="submit"]').click();
}

export async function signIn(page: Page, email: string, password: string = PASSWORD): Promise<void> {
  await submitSignIn(page, email, password);
  await expect(page).toHaveURL(/\/feed$/);
}

export async function signedInPage(browser: Browser, angler: Angler): Promise<Page> {
  const context = await newVisitor(browser);
  const page = await context.newPage();
  await signIn(page, angler.email);
  return page;
}

// The icon font is render-blocking but large; until it arrives an icon is its
// ligature name in a fallback face ("dynamic_feed"), wide enough to push the
// phone-width bottom bar's last items off screen. Wait for it before using the
// primary navigation, as a person would wait for the page to settle.
export async function fontsReady(page: Page): Promise<void> {
  await page.waitForFunction(() => document.fonts.status === 'loaded' && document.fonts.check('24px "Material Symbols Outlined"'));
}

// Follows a primary-navigation link the way each layout offers it: the app bar
// on desktop; on a phone the bottom bar, or its "More" page for the rest.
export async function navigate(page: Page, testInfo: TestInfo, href: string): Promise<void> {
  await fontsReady(page);
  if (!isMobile(testInfo)) {
    await page.locator(`.m3-app-bar__nav a[href="${href}"]`).click();
  } else if (await page.locator(`.m3-bottom-nav a[href="${href}"]`).count()) {
    await page.locator(`.m3-bottom-nav a[href="${href}"]`).click();
  } else {
    await page.locator('.m3-bottom-nav a[href="/menu"]').click();
    await fontsReady(page);
    await page.locator(`.app-menu a[href="${href}"]`).click();
  }
  await expect(page).toHaveURL(new RegExp(`${href.replace(/[/?]/g, '\\$&')}$`));
}

export async function expectFlash(page: Page, text: string | RegExp): Promise<void> {
  await expect(page.locator('#flash').filter({ hasText: text }).first()).toBeVisible();
}

// Turbo paints this inside a frame whose response had no matching frame: the
// "broken frame" a failed or redirected frame request leaves behind.
export async function expectNoBrokenFrame(page: Page): Promise<void> {
  await expect(page.getByText('Content missing')).toHaveCount(0);
}

type StubCall = Record<string, string | number | boolean>;

export async function stubCalls(kind: 'azure' | 'moderation' | 'geocode'): Promise<StubCall[]> {
  const response = await fetch(`${STUBS}/__calls?kind=${kind}`);
  return (await response.json()) as StubCall[];
}

export type Mail = { to: string[]; from: string; subject: string; body: string };

export async function mailFor(address: string): Promise<Mail[]> {
  const response = await fetch(`${STUBS}/__mail?to=${encodeURIComponent(address.toLowerCase())}`);
  return (await response.json()) as Mail[];
}

// Waits for a message to arrive in the SMTP sink and returns it.
export async function waitForMail(address: string, subject: RegExp, timeout = 20_000): Promise<Mail> {
  let found: Mail | undefined;
  await expect
    .poll(async () => {
      found = (await mailFor(address)).find((message) => subject.test(message.subject));
      return Boolean(found);
    }, { message: `mail to ${address} matching ${subject}`, timeout })
    .toBe(true);
  return found as Mail;
}

function pngChunk(type: string, data: Buffer): Buffer {
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  const body = Buffer.concat([Buffer.from(type, 'latin1'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(zlib.crc32(body) >>> 0);
  return Buffer.concat([length, body, crc]);
}

// A small solid-colour PNG, built here so no binary fixture is committed. The
// note lands in a tEXt chunk: it makes every upload's bytes unique (so the
// moderation stub's record can be matched to this exact file) and carries the
// marker the stub reports as unsafe.
export function pngFixture(note: string, rgb: [number, number, number] = [30, 120, 200]): Buffer {
  const size = 32;
  const header = Buffer.alloc(13);
  header.writeUInt32BE(size, 0);
  header.writeUInt32BE(size, 4);
  header.set([8, 2, 0, 0, 0], 8);
  const row = Buffer.concat([Buffer.from([0]), Buffer.concat(Array.from({ length: size }, () => Buffer.from(rgb)))]);
  const pixels = Buffer.concat(Array.from({ length: size }, () => row));
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    pngChunk('IHDR', header),
    pngChunk('tEXt', Buffer.from(`Comment\0${note}`, 'latin1')),
    pngChunk('IDAT', zlib.deflateSync(pixels)),
    pngChunk('IEND', Buffer.alloc(0)),
  ]);
}

// Rack::Attack counts each throttle in fixed windows aligned to the clock: a
// twenty-minute limit starts a fresh count at :00, :20 and :40. Attempts that
// straddle one of those moments are split between two windows and the limit is
// never reached, so a step asserting "the sixth attempt is refused" must run
// inside one window. When fewer than `neededSeconds` are left in the current
// window, this waits for the next one to begin (and gives the test that time).
export async function insideOneThrottleWindow(page: Page, testInfo: TestInfo, periodSeconds: number,
  neededSeconds: number): Promise<void> {
  const left = periodSeconds - ((Date.now() / 1000) % periodSeconds);
  if (left > neededSeconds) return;
  const wait = Math.ceil(left + 1) * 1000;
  testInfo.setTimeout(testInfo.timeout + wait);
  await page.waitForTimeout(wait); // sleep-ok: waits for a known moment, the start of the next throttle window
}
