import { expect, type Browser, type BrowserContext, type Locator, type Page, type TestInfo } from '@playwright/test';
import { randomInt } from 'node:crypto';
import zlib from 'node:zlib';

// Shared plumbing for e2e/journeys.spec.ts: per-journey anglers, sign-in, the
// local stub server's records, and image fixtures built in memory.

const BACKDOOR = `http://127.0.0.1:${process.env.E2E_BACKDOOR_PORT || 4011}`;
const STUBS = `http://127.0.0.1:${process.env.E2E_STUB_PORT || 4010}`;

export const PASSWORD = 'journey-Passw0rd!';
// Mirrors e2e/support/stubs.mjs: the moderation stub flags a photo this many
// pixels tall (the app sends it a transcoded JPEG, so only pixels survive).
export const UNSAFE_PHOTO_HEIGHT = 17;

// The iOS shell's user agent (the same string e2e/gates/third_party.spec.ts
// uses). "Turbo Native" in it makes Rails render the `:app` variant
// (application.html+app.erb: no web app bar, no bottom nav).
export const NATIVE_USER_AGENT = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 '
  + '(KHTML, like Gecko) Mobile/15E148 Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS;';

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

// The journeys are about this app, so the browser only talks to it. The app
// serves its own fonts, scripts and styles; what is left that would leave the
// machine (map tiles, the Google Maps script, video embeds) is not asserted on
// here, so it is refused: a slow CDN cannot hold a page's load event.
//
// `hang` is the harsher stand-in, used by e2e/gates/third_party.spec.ts: the
// request is accepted and never answered, which is what an unreachable or
// stalled host looks like to a browser (a refusal fails fast; a stall is what
// used to freeze the app while a font stylesheet was render-blocking).
const LOCAL_HOSTS = /^(https?|wss?):\/\/(127\.0\.0\.1|localhost)[:/]/;

export type ThirdParty = 'refuse' | 'hang';
export type VisitorOptions = { thirdParty?: ThirdParty; userAgent?: string; timezoneId?: string; seen?: string[] };

async function keepTrafficLocal(context: BrowserContext, mode: ThirdParty, seen?: string[]): Promise<void> {
  await context.route((url) => !LOCAL_HOSTS.test(url.href) && /^(https?|wss?):$/.test(url.protocol), (route) => {
    seen?.push(route.request().url());
    if (mode === 'hang') return new Promise<void>(() => {});
    return route.abort();
  });
}

// A browser of its own for one angler (or one signed-out visitor). Each gets a
// distinct client address: Rack::Attack throttles per IP for real in this boot,
// and every journey would otherwise share 127.0.0.1's allowance.
export async function newVisitor(browser: Browser, options: VisitorOptions = {}): Promise<BrowserContext> {
  const address = `198.${randomInt(18, 20)}.${randomInt(1, 255)}.${randomInt(1, 255)}`;
  const context = await browser.newContext({
    storageState: { cookies: [], origins: [] },
    extraHTTPHeaders: { 'X-Forwarded-For': address },
    ...(options.userAgent ? { userAgent: options.userAgent } : {}),
    ...(options.timezoneId ? { timezoneId: options.timezoneId } : {}),
  });
  await keepTrafficLocal(context, options.thirdParty ?? 'refuse', options.seen);
  return context;
}

// @material/web fields are form-associated custom elements: focus the host and
// type, as a person does, so the value reaches the form.
//
// A page that arrives from a full-page POST (a refused sign-up) shows its text
// before its deferred script bundle has defined those elements; a click and
// keystrokes sent to an undefined host are lost without a trace. So first wait
// until the host's element is defined (only a name with a hyphen can be a
// custom element; customElements.whenDefined throws on any other), and after
// typing check that the text is in the field, so lost keystrokes fail here,
// naming the field, and not ten seconds later at a missing flash. The check
// never prints the value (it may be a password).
//
// `expected` is what the field must hold when that differs from the keys
// typed: a date field typed as 01151990 holds 1990-01-15.
//
// `clear` empties the field first (a form that arrives pre-filled, such as the
// catch form's bait from the last catch, S2F-100).
export async function typeInto(page: Page, selector: string, text: string,
  options: { expected?: string; clear?: boolean } = {}): Promise<void> {
  const field = page.locator(selector);
  await field.evaluate(async (element) => {
    const name = element.localName;
    if (!name.includes('-')) return;
    await customElements.whenDefined(name);
    await (element as HTMLElement & { updateComplete?: Promise<unknown> }).updateComplete;
  });
  await field.click();
  if (options.clear) {
    await page.keyboard.press('ControlOrMeta+a');
    await page.keyboard.press('Delete');
    await expect.poll(() => field.evaluate((element) => String((element as HTMLInputElement).value ?? '')), {
      message: `${selector} was not emptied before typing`,
    }).toBe('');
  }
  await field.pressSequentially(text);
  const label = (await field.getAttribute('name')) ?? selector;
  const { expected } = options;
  await expect
    .poll(() => field.evaluate((element, [typed, wanted]) => {
      const value = String((element as HTMLInputElement).value ?? '');
      return wanted === undefined ? value.endsWith(typed as string) : value === wanted;
    }, [text, expected] as const), {
      message: `typed text did not arrive in ${label}: its value ${expected === undefined
        ? 'does not end with the typed text' : 'is not the expected value'} (keystrokes lost?)`,
    })
    .toBe(true);
}

// Replaces whatever a Material field holds (edit forms arrive pre-filled).
export async function retype(page: Page, selector: string, text: string): Promise<void> {
  const field = page.locator(selector);
  await field.click();
  await page.keyboard.press('ControlOrMeta+a');
  await page.keyboard.press('Delete');
  await field.pressSequentially(text);
}

// Picks an option of an <md-outlined-select>. The menu animates open, and when
// it opens upwards its items slide into place during the animation: a click
// on an option before the animation ends can land where the option no longer
// is and select nothing (reproduced locally, about one time in six, with the
// select near the bottom of the viewport). So open it, wait for its public
// `opened` event (fired after the animations), then click.
//
// Then wait for its `closed` event too. The menu shrinks as it closes, and for
// a moment before it is hidden it is back at full height, over whatever is
// below the select. Playwright checks what it hits only as the mouse goes down:
// a click made meanwhile can go down on a button below and come up on the menu,
// and the button never gets it (a trip's "Add Spot", CI run 53062472263).
export async function chooseOption(select: Locator, option: Locator): Promise<void> {
  const heard = (name: 'opened' | 'closed') => select.evaluateHandle((element, type) => {
    const fired = new Promise<void>((resolve) => {
      element.addEventListener(type, () => resolve(), { once: true });
    });
    return { fired };
  }, name);
  const opened = await heard('opened');
  await select.click();
  await opened.evaluate(({ fired }) => fired);
  const closed = await heard('closed');
  await option.click();
  await closed.evaluate(({ fired }) => fired);
}

// Clicks a Turbo form's submit control once and proves the click started a
// submission: Turbo fires `turbo:submit-start` on the form the moment it sends
// one. If none starts within the expect timeout, it fails here, naming the
// control and what the page showed, instead of seconds later at a missing
// flash that could also mean a slow or failed response. It never clicks again.
// The failure also says whether the form's `submit` event fired and which
// fields the browser found invalid (by name only, never a value). Those two are
// heard in the capture phase on `window`, before any listener on the page or
// the form can stop the event, and every listener is removed once it is known.
type SubmitSignals = { started: boolean; submitted: boolean; invalid: string[] };
type SubmitWatch = { seen: SubmitSignals; stop: () => void };

export async function submitForm(page: Page, submitter: Locator, options: { timeout?: number } = {}): Promise<void> {
  const label = ((await submitter.innerText()).trim() || 'submit').replace(/\s+/g, ' ');
  const watch = await submitter.evaluateHandle((element): SubmitWatch => {
    const form = (element as HTMLElement & { form?: HTMLFormElement | null }).form ?? element.closest('form');
    if (!form) throw new Error('submitForm: the submit control is not in a form');
    const seen: SubmitSignals = { started: false, submitted: false, invalid: [] };
    const onStart = (event: Event) => { if (event.target === form) seen.started = true; };
    const onSubmit = (event: Event) => { if (event.target === form) seen.submitted = true; };
    const onInvalid = (event: Event) => {
      const field = event.target as Element;
      if (form.contains(field)) seen.invalid.push(field.getAttribute('name') || field.id || field.localName);
    };
    window.addEventListener('turbo:submit-start', onStart, { capture: true });
    window.addEventListener('submit', onSubmit, { capture: true });
    window.addEventListener('invalid', onInvalid, { capture: true });
    const stop = () => {
      window.removeEventListener('turbo:submit-start', onStart, { capture: true });
      window.removeEventListener('submit', onSubmit, { capture: true });
      window.removeEventListener('invalid', onInvalid, { capture: true });
    };
    return { seen, stop };
  });
  await submitter.click();
  try {
    await expect.poll(() => watch.evaluate(({ seen }) => seen.started), options).toBe(true);
  } catch (error) {
    const seen = await watch.evaluate(({ seen: signals }) => ({ ...signals, invalid: [...signals.invalid] })).catch(() => null);
    const detail = seen
      ? `submit event: ${seen.submitted ? 'fired' : 'not fired'}; invalid fields: ${seen.invalid.join(', ') || 'none'}`
      : 'submit event: (could not be read)';
    throw new Error(`the ${label} click did not submit the form (no turbo:submit-start; ${detail})\n`
      + `${await whatThePageShows(page)}`, { cause: error });
  } finally {
    await watch.evaluate(({ stop }) => stop()).catch(() => undefined);
    await watch.dispose().catch(() => undefined);
  }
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
  await scriptsRunning(page);
}

export async function signedInPage(browser: Browser, angler: Angler, options: VisitorOptions = {}): Promise<Page> {
  const context = await newVisitor(browser, options);
  const page = await context.newPage();
  await signIn(page, angler.email);
  return page;
}

// The page does not scroll sideways. Compared with the configured viewport, not
// window.innerWidth: a mobile browser widens its layout viewport to fit content
// that overflows, so innerWidth grows with the very thing this looks for.
export async function expectFitsScreen(page: Page): Promise<void> {
  const limit = page.viewportSize()!.width;
  expect(await page.evaluate(() => document.documentElement.scrollWidth), 'the page is no wider than the screen')
    .toBeLessThanOrEqual(limit);
}

// Until the icon font arrives (it is preloaded from the app's own assets) an
// icon is its ligature name ("dynamic_feed"), wide enough to push the
// phone-width bottom bar's last items off screen. Wait for it before using the
// primary navigation, as a person would wait for the page to settle.
export async function fontsReady(page: Page): Promise<void> {
  await page.waitForFunction(() => document.fonts.status === 'loaded' && document.fonts.check('24px "Material Symbols Outlined"'));
}

// Until the deferred application.js has run, a page shows its links but Turbo
// does not follow them: a click loads the link's whole page, also when the link
// belongs in a frame ("Log a Catch" then opens /catches/new instead of the form
// in the logbook, where the saved catch's card would appear). page.goto and
// page.reload wait for the load event, which comes after the script; a page
// reached by a click or a form does not, so wait for Turbo's session there.
export async function scriptsRunning(page: Page): Promise<void> {
  await page.waitForFunction(() => (window as unknown as { Turbo?: { session?: { started?: boolean } } })
    .Turbo?.session?.started === true);
}

// Follows a primary-navigation link the way each layout offers it: the app bar
// on desktop; on a phone the bottom bar, or its "More" page for the rest.
// On a phone it waits for the bottom bar before counting its links: right
// after sign-in the bar may not be parsed yet, a count of 0 would send a
// bottom-bar link to "More", and /menu never lists those (I-041).
// Every page on the way, and the one it arrives on, has its scripts running
// before anything there is clicked.
export async function navigate(page: Page, testInfo: TestInfo, href: string): Promise<void> {
  await fontsReady(page);
  await scriptsRunning(page);
  if (!isMobile(testInfo)) {
    await page.locator(`.m3-app-bar__nav a[href="${href}"]`).click();
  } else if (await bottomNavHas(page, href)) {
    await page.locator(`.m3-bottom-nav a[href="${href}"]`).click();
  } else {
    await page.locator('.m3-bottom-nav a[href="/menu"]').click();
    await expect(page).toHaveURL(/\/menu$/);
    await fontsReady(page);
    await scriptsRunning(page);
    await page.locator(`.app-menu a[href="${href}"]`).click();
  }
  await expect(page).toHaveURL(new RegExp(`${href.replace(/[/?]/g, '\\$&')}$`));
  await scriptsRunning(page);
}

async function bottomNavHas(page: Page, href: string): Promise<boolean> {
  const bar = page.locator('.m3-bottom-nav');
  await expect(bar).toBeVisible();
  await expect(bar.locator('a[href="/menu"]')).toBeVisible();
  return (await bar.locator(`a[href="${href}"]`).count()) > 0;
}

// When the flash is missing, the failure says what the page showed instead:
// its path (no query string: it can hold a token), the visible #flash text and
// the form's error messages. It never reads an input's value, so no password,
// token or email address the test typed can reach the log (the post-deploy
// gate's log is public).
export async function expectFlash(page: Page, text: string | RegExp,
  options: { timeout?: number } = {}): Promise<void> {
  try {
    await expect(page.locator('#flash').filter({ hasText: text }).first()).toBeVisible(options);
  } catch (error) {
    const reason = (error as Error).message.split('\n')[0];
    throw new Error(`expected flash ${text} is not on the page (${reason})\n${await whatThePageShows(page)}`, { cause: error });
  }
}

async function whatThePageShows(page: Page): Promise<string> {
  try {
    const path = new URL(page.url()).pathname;
    const flash = page.locator('#flash');
    const flashText = (await flash.count()) ? (await flash.first().innerText()).trim().replace(/\s+/g, ' ') : '';
    const errors = (await page.locator('#error_explanation .error-message').allInnerTexts())
      .map((message) => message.trim()).filter(Boolean);
    return `the page showed: path ${path}; #flash: ${flashText || 'none'}; form errors: ${errors.length ? errors.join(' | ') : 'none'}`;
  } catch {
    return 'the page showed: (could not be read)';
  }
}

// Turbo paints this inside a frame whose response had no matching frame: the
// "broken frame" a failed or redirected frame request leaves behind.
export async function expectNoBrokenFrame(page: Page): Promise<void> {
  await expect(page.getByText('Content missing')).toHaveCount(0);
}

type StubCall = Record<string, string | number | boolean>;

export async function stubCalls(kind: 'azure' | 'moderation' | 'geocode' | 'nws'): Promise<StubCall[]> {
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
// note lands in a tEXt chunk and makes every upload's bytes unique. The app
// strips it when it transcodes the photo for moderation, so a journey matches
// the moderation stub's record by `size` (pick one unique to the run) and makes
// the stub flag a photo by giving it UNSAFE_PHOTO_HEIGHT.
export function pngFixture(note: string, rgb: [number, number, number] = [30, 120, 200],
  size: { width: number; height: number } = { width: 32, height: 32 }): Buffer {
  const header = Buffer.alloc(13);
  header.writeUInt32BE(size.width, 0);
  header.writeUInt32BE(size.height, 4);
  header.set([8, 2, 0, 0, 0], 8);
  const row = Buffer.concat([Buffer.from([0]), Buffer.concat(Array.from({ length: size.width }, () => Buffer.from(rgb)))]);
  const pixels = Buffer.concat(Array.from({ length: size.height }, () => row));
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
