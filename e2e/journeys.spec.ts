import { test, expect, type Browser, type Locator, type Page, type Route, type TestInfo } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import {
  NATIVE_USER_AGENT, PASSWORD, UNSAFE_PHOTO_HEIGHT, backdoor, chooseOption, expectFitsScreen, expectFlash, expectNoBrokenFrame, fontsReady, insideOneThrottleWindow, isMobile, mailFor, navigate, newVisitor, pngFixture,
  runId, seedAnglers, signIn, signedInPage, stubCalls, submitForm, submitSignIn, typeInto, waitForMail,
} from './support/journey';

// Complete angler journeys, walked start to finish in a real browser against
// the app the CI `e2e` job boots: real Postgres, the built JS/CSS bundles, jobs
// through Solid Queue inside Puma, Action Cable and the cache through Redis,
// mail over SMTP, CSRF protection on. Only what would leave the machine is
// replaced, at the network boundary, by e2e/support/stubs.mjs (Azure OpenAI,
// Azure Content Safety, Nominatim, the SMTP server).
//
// Every journey makes its own anglers (unique per run and retry), so journeys
// are independent of each other and of order, and run in parallel. Each runs
// at a desktop and a mobile viewport (the two `journeys-*` projects). They
// write, so they are only collected when E2E_JOURNEYS=1 (playwright.config.ts).
test.describe.configure({ mode: 'parallel' });

// Logs a catch the way an angler does: the logbook's "Log a catch", the
// species combobox, weight, length and notes under the details summary, a
// photo, and the share checkbox. Returns the catch's path, read from its card
// in the logbook (found by its notes, which carry the run id).
type CatchEntry = { species: string; photo: Buffer; weight: string; length: string; notes: string; share: boolean };

async function logCatchThroughForm(page: Page, testInfo: TestInfo, entry: CatchEntry): Promise<string> {
  await navigate(page, testInfo, '/catches');
  await page.getByRole('link', { name: /log a catch|log your first catch/i }).first().click();
  const picker = page.locator('.m3-combobox');
  await picker.locator('md-outlined-text-field').click();
  await picker.locator('md-outlined-text-field').pressSequentially(entry.species);
  await picker.locator('[role="option"]').filter({ hasText: entry.species }).click();
  await page.locator('.m3-catch-details__summary').click();
  await typeInto(page, '#catch_weight', entry.weight);
  await typeInto(page, '#catch_length', entry.length);
  await typeInto(page, '#catch_notes', entry.notes);
  await page.locator('#catch_photo').setInputFiles({ name: 'catch.png', mimeType: 'image/png', buffer: entry.photo });
  await expect(page.locator('.m3-photo-feedback')).toBeVisible();
  if (entry.share) await page.locator('md-checkbox[name="catch[public]"]').click();
  await page.locator('form[action="/catches"] md-filled-button[type="submit"]').click();
  await expectFlash(page, 'Catch was successfully logged.');
  const card = page.locator('turbo-frame[id^="catch_"]').filter({ hasText: entry.notes });
  await expect(card).toBeVisible();
  return `/catches/${((await card.getAttribute('id')) as string).replace('catch_', '')}`;
}

// A day `days` after `from`, at 09:00 local time, as the "Y-m-d H:i" text the
// trip form's date fields submit.
function daysFrom(from: Date, days: number): string {
  const date = new Date(from.getFullYear(), from.getMonth(), from.getDate() + days, 9, 0);
  const pad = (part: number) => String(part).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

// flatpickr owns the trip's date fields. On a phone it hides them behind the
// phone's own date-time input, which a person fills in; the test does the same
// (S2F-185: calling setDate(date, true) on that phone instance crashes in
// flatpickr's buildMonthSwitch when the year changes, because it has no
// calendar, but no angler's tap goes through that call). On desktop the
// calendar has no typing, so the date is set through flatpickr's own API.
async function pickTripDate(page: Page, field: 'start_date' | 'end_date', value: string): Promise<void> {
  const onPhone = await page.locator(`#trip_${field}`).evaluate(
    (input) => (input as HTMLInputElement & { _flatpickr: { isMobile: boolean } })._flatpickr.isMobile);
  if (onPhone) {
    await page.locator(`input.${field}.flatpickr-mobile`).fill(value.replace(' ', 'T'));
    await expect(page.locator(`#trip_${field}`)).toHaveValue(value);
    return;
  }
  await page.locator(`#trip_${field}`).evaluate((input, date) => {
    (input as HTMLInputElement & { _flatpickr: { setDate: (d: string, fire: boolean) => void } })._flatpickr.setDate(date, true);
  }, value);
  await expect(page.locator(`#trip_${field}`)).toHaveValue(value);
}

// S2F-210 (delete_confirm): clicks a Delete link that asks first, answers
// Turbo's confirm dialog, and returns the question it asked. Playwright would
// dismiss an unanswered dialog on its own, so the answer is always explicit.
async function answerDeleteConfirm(page: Page, link: Locator, answer: 'accept' | 'dismiss'): Promise<string> {
  let asked = '';
  page.once('dialog', async (dialog) => {
    asked = dialog.message();
    await (answer === 'accept' ? dialog.accept() : dialog.dismiss());
  });
  await link.click();
  await expect.poll(() => asked, `${link} asked nothing before deleting`).not.toBe('');
  return asked;
}

test.describe('angler journeys', () => {
  test('new angler: sign up, confirm, accept terms, tour, profile and avatar', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const email = `j-${run}-newbie@example.test`;
    const context = await newVisitor(browser);
    const page = await context.newPage();

    // The landing page opens on the sign-up tab.
    await page.goto('/');
    const signUp = page.locator('form[action="/users"]');
    await typeInto(page, 'form[action="/users"] md-outlined-text-field[name="user[email]"]', email);
    await typeInto(page, 'form[action="/users"] md-outlined-text-field[name="user[password]"]', PASSWORD);
    await typeInto(page, 'form[action="/users"] md-outlined-text-field[name="user[password_confirmation]"]', PASSWORD);
    await typeInto(page, 'form[action="/users"] md-outlined-text-field[name="user[birthdate]"]', '01151990', { expected: '1990-01-15' });

    // The sign-up form has a submit-timing trap: a form sent back within four
    // seconds of being rendered is treated as a bot. People are slower than that.
    // sleep-ok: the four seconds are the behaviour under test; there is nothing on the page to wait for
    await page.waitForTimeout(4_500);

    // Terms not ticked: no account, and the reason is on the page.
    await signUp.locator('md-filled-button[type="submit"]').click();
    await expect(page.getByText(/agreed to terms must be accepted/i).first()).toBeVisible();
    expect(await mailFor(email)).toEqual([]);
    // The refusal is a new page: its text shows before its deferred scripts
    // have run. Never 'load' (in production that also waits for Turnstile's
    // third-party script); typeInto also waits for the fields to be defined.
    await page.waitForLoadState('domcontentloaded');

    await typeInto(page, 'form[action="/users"] md-outlined-text-field[name="user[password]"]', PASSWORD);
    await typeInto(page, 'form[action="/users"] md-outlined-text-field[name="user[password_confirmation]"]', PASSWORD);
    await signUp.locator('md-checkbox[name="user[agreed_to_terms]"]').click();
    await page.waitForTimeout(4_500); // sleep-ok: the same four-second trap, on the re-rendered form
    await signUp.locator('md-filled-button[type="submit"]').click();
    await expectFlash(page, /confirmation link has been sent/i);

    // Unconfirmed accounts cannot sign in yet.
    await submitSignIn(page, email, PASSWORD);
    await expectFlash(page, /confirm your email address/i);
    await expect(page).not.toHaveURL(/\/feed/);

    // The confirmation mail went out over SMTP; follow its link.
    const confirmation = await waitForMail(email, /confirm/i);
    const link = confirmation.body.match(/http:\/\/[^"\s]+confirmation_token=[\w-]+/)?.[0];
    expect(link, 'confirmation link in the mail').toBeTruthy();
    await page.goto(new URL(link as string).pathname + new URL(link as string).search);
    await expectFlash(page, /successfully confirmed/i);
    // Confirming is what triggers the welcome mail (a queued job).
    await waitForMail(email, /welcome to spot2fish/i);

    await signIn(page, email);

    // First visit to the feed: the onboarding tour, start to finish.
    const tour = page.locator('.shepherd-element');
    await expect(tour.filter({ hasText: 'Welcome aboard!' })).toBeVisible();
    const tourSaved = page.waitForResponse((response) => response.url().includes('/abraham_histories')
      && response.request().method() === 'POST');
    // Walk it by its primary button. After each click, wait until that step is
    // no longer showing, so the next pass reads the following step and never
    // the one still on its way out.
    const showing = tour.locator('.shepherd-title:visible');
    for (let step = 0; step < 12; step += 1) {
      const title = (await showing.first().innerText()).trim();
      const primary = tour.locator('.shepherd-button:not(.shepherd-button-secondary):visible').last();
      const label = (await primary.innerText()).trim();
      await primary.click();
      await expect(showing.filter({ hasText: title })).toHaveCount(0);
      if (label === 'Done') break;
    }
    await expect(tour).toHaveCount(0);
    expect((await tourSaved).status(), 'tour completion saved').toBe(201);

    // Completed means completed: it does not come back.
    await page.reload();
    await expect(page.locator("[aria-label='Filter feed by type']")).toBeVisible();
    await page.waitForTimeout(1000); // sleep-ok: proving the tour does not come back needs a wait
    await expect(page.locator('.shepherd-element')).toHaveCount(0);

    // Profile: a display name and one of the preset avatars.
    if (isMobile(testInfo)) {
      await navigate(page, testInfo, '/me/edit');
    } else {
      await page.locator('.m3-app-bar__account').click();
      await page.getByRole('link', { name: /edit profile/i }).click();
    }
    await expect(page).toHaveURL(/\/me\/edit$/);
    await expect(page.locator('.m3-avatar-picker__img')).toHaveCount(10);
    await page.locator('.m3-avatar-picker__option').nth(3).click();
    await typeInto(page, '#user_display_name', `Newbie ${run}`);
    await page.locator('md-filled-button[type="submit"]').click();

    await expect(page).toHaveURL(/\/profiles\/\d+$/);
    await expectFlash(page, 'Profile updated.');
    await page.reload();
    await expect(page.getByRole('heading', { level: 1 })).toHaveText(`Newbie ${run}`);
    const avatar = page.locator('.m3-profile-header img').first();
    await expect(avatar).toHaveAttribute('src', /rails\/active_storage/);
    // The image arrives after the page: poll until it has decoded, do not read it once.
    await expect.poll(() => avatar.evaluate((img: HTMLImageElement) => img.complete && img.naturalWidth > 0)).toBe(true);

    // With an avatar set, the preset gallery is no longer offered.
    await page.goto('/me/edit');
    await expect(page.locator('.m3-avatar-picker')).toHaveCount(0);
    await context.close();
  });

  // The sign-up form is a full-page POST: a refused submission comes back as a
  // new page, whose error text is visible as soon as the HTML is parsed, while
  // the script bundle that defines the Material fields may still be on its
  // way. Here that bundle is held back for two seconds (only for the pages
  // after the first POST /users went out), and nothing else waits for it: the
  // shared typing helper must, or the keystrokes into the not-yet-defined
  // fields are lost and the second submission never leaves the browser (the
  // v136 post-deploy gate failure, docs/test_reliability.md).
  test('sign-up: the second submission after a refused one is sent even when the re-rendered page\'s scripts are slow',
    async ({ browser }, testInfo) => {
      const run = runId(testInfo);
      const email = `j-${run}-slowjs@example.test`;
      const context = await newVisitor(browser);
      let submitted = false;
      await context.route(/\/assets\/application-[^/]*\.js(\?.*)?$/, async (route) => {
        // sleep-ok: a slow network response is the condition under test; nothing in the page can be waited for
        if (submitted) await new Promise((resolve) => { setTimeout(resolve, 2_000); });
        await route.continue();
      });
      const page = await context.newPage();
      page.on('request', (request) => {
        if (request.method() === 'POST' && new URL(request.url()).pathname === '/users') submitted = true;
      });

      await page.goto('/');
      const signUp = page.locator('form[action="/users"]');
      const field = (name: string) => `form[action="/users"] md-outlined-text-field[name="user[${name}]"]`;
      await typeInto(page, field('email'), email);
      await typeInto(page, field('password'), PASSWORD);
      await typeInto(page, field('password_confirmation'), PASSWORD);
      await typeInto(page, field('birthdate'), '01151990', { expected: '1990-01-15' });
      await page.waitForTimeout(4_500); // sleep-ok: the sign-up form's four-second bot trap

      await signUp.locator('md-filled-button[type="submit"]').click();
      await expect(page.getByText(/agreed to terms must be accepted/i).first()).toBeVisible();

      // Straight on, as a fast runner does: no wait for the page's scripts.
      await typeInto(page, field('password'), PASSWORD);
      await typeInto(page, field('password_confirmation'), PASSWORD);
      await signUp.locator('md-checkbox[name="user[agreed_to_terms]"]').click();
      await page.waitForTimeout(4_500); // sleep-ok: the same four-second trap, on the re-rendered form
      await signUp.locator('md-filled-button[type="submit"]').click();
      await expectFlash(page, /confirmation link has been sent/i);
      await context.close();
    });

  // A missing flash on the production gate leaves only its log line (no
  // screenshot, no trace), so that line must say what the page showed, and
  // nothing typed into it.
  test('expectFlash names what the page showed when the flash is missing', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const email = `j-${run}-noflash@example.test`;
    const context = await newVisitor(browser);
    const page = await context.newPage();

    await page.goto('/');
    const field = (name: string) => `form[action="/users"] md-outlined-text-field[name="user[${name}]"]`;
    await typeInto(page, field('email'), email);
    await typeInto(page, field('password'), PASSWORD);
    await typeInto(page, field('password_confirmation'), PASSWORD);
    await typeInto(page, field('birthdate'), '01151990', { expected: '1990-01-15' });
    await page.waitForTimeout(4_500); // sleep-ok: the sign-up form's four-second bot trap
    await page.locator('form[action="/users"] md-filled-button[type="submit"]').click();
    await expect(page.getByText(/agreed to terms must be accepted/i).first()).toBeVisible();

    let message = '';
    await expect(expectFlash(page, /confirmation link has been sent/i, { timeout: 1_000 })
      .catch((error: Error) => { message = error.message; throw error; })).rejects.toThrow(/the page showed/);
    expect(message).toContain('path /users;');
    expect(message).toMatch(/#flash: [^;]+;/);
    expect(message).toMatch(/form errors: [^\n]*agreed to terms must be accepted/i);
    expect(message).not.toContain(PASSWORD);
    expect(message).not.toContain(email);
    await context.close();
  });

  // A Save click that starts no submission must fail there, saying so, and
  // not ten seconds later at a missing flash that could mean anything. Here
  // the form's submission is cancelled before it starts (S2F-043).
  test('submitting helper names a click that did not submit the form', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }]);
    const { id } = await backdoor<{ id: number }>('spot', {
      user_id: anglers.owner.id, name: `Unsent ${run}`, lat: '27.12345', long: '-82.65432', visibility: 'private_spot',
      city: 'Stubhaven', state: 'Florida',
    });
    const owner = await signedInPage(browser, anglers.owner);
    await owner.goto(`/spots/${id}/edit`);
    const save = owner.locator('form md-filled-button[type="submit"]');
    await save.evaluate((element) => {
      const page = window as Window & { saveClicks?: number };
      page.saveClicks = 0;
      element.addEventListener('click', () => { page.saveClicks = (page.saveClicks ?? 0) + 1; });
      element.closest('form')?.addEventListener('submit', (event) => {
        event.preventDefault();
        event.stopImmediatePropagation();
      }, { capture: true });
    });

    let message = '';
    await expect(submitForm(owner, save, { timeout: 1_000 })
      .catch((error: Error) => { message = error.message; throw error; })).rejects.toThrow(/did not submit the form/);
    expect(message).toContain('the Save click did not submit the form');
    // The form's own listener stopped the event, yet it did fire: say so.
    expect(message).toContain('submit event: fired; invalid fields: none');
    expect(message).toContain(`path /spots/${id}/edit;`);
    expect(message).toContain('#flash: none;');
    expect(message).toContain('form errors: none');
    // One click, never a second one to get a submission after all.
    expect(await owner.evaluate(() => (window as Window & { saveClicks?: number }).saveClicks)).toBe(1);
    await owner.context().close();
  });

  // A Save the browser refuses (a field fails its constraint) fires no submit
  // event: the message names the invalid fields, never what is in them.
  test('submitting helper names the invalid fields of a form the browser refused to submit', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }]);
    const { id } = await backdoor<{ id: number }>('spot', {
      user_id: anglers.owner.id, name: `Unsent ${run}`, lat: '27.12345', long: '-82.65432', visibility: 'private_spot',
      city: 'Stubhaven', state: 'Florida',
    });
    const owner = await signedInPage(browser, anglers.owner);
    await owner.goto(`/spots/${id}/edit`);
    const secret = `Leaky${run.replace(/\W/g, '')}`;
    await owner.locator('#spot_name').evaluate((field) => { (field as HTMLInputElement).value = ''; });
    await owner.locator('#spot_text').evaluate((field, value) => {
      field.setAttribute('pattern', '[0-9]+');
      (field as HTMLInputElement).value = value;
    }, secret);
    const save = owner.locator('form md-filled-button[type="submit"]');

    let message = '';
    await expect(submitForm(owner, save, { timeout: 1_000 })
      .catch((error: Error) => { message = error.message; throw error; })).rejects.toThrow(/did not submit the form/);
    expect(message).toContain('submit event: not fired; invalid fields: spot[name], spot[text]');
    expect(message).not.toContain(secret);
    await owner.context().close();
  });

  // Only the Save button's own form counts (QA, S2F-043): a submission that
  // another form on the page starts at the same moment must not pass for the
  // one the click was meant to send.
  test('submitting helper is not fooled by another form starting a submission', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }]);
    const { id } = await backdoor<{ id: number }>('spot', {
      user_id: anglers.owner.id, name: `Unsent ${run}`, lat: '27.12345', long: '-82.65432', visibility: 'private_spot',
      city: 'Stubhaven', state: 'Florida',
    });
    const owner = await signedInPage(browser, anglers.owner);
    await owner.goto(`/spots/${id}/edit`);
    const save = owner.locator('form md-filled-button[type="submit"]');
    await save.evaluate((element) => {
      const other = document.createElement('form');
      document.body.append(other);
      element.closest('form')?.addEventListener('submit', (event) => {
        event.preventDefault();
        event.stopImmediatePropagation();
        other.dispatchEvent(new CustomEvent('turbo:submit-start', { bubbles: true }));
      }, { capture: true });
    });

    let message = '';
    await expect(submitForm(owner, save, { timeout: 1_000 })
      .catch((error: Error) => { message = error.message; throw error; })).rejects.toThrow(/did not submit the form/);
    expect(message).toContain('the Save click did not submit the form (no turbo:submit-start; submit event: fired');
    await owner.context().close();
  });

  test('spots: private stays private, public is fuzzed for everyone else, delete', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }, { key: 'viewer' }]);
    const owner = await signedInPage(browser, anglers.owner);
    const viewer = await signedInPage(browser, anglers.viewer);
    const visitor = await (await newVisitor(browser)).newPage();

    const name = `Honey Hole ${run}`;
    // Exact pin, unique to this run; everyone but the owner may only ever see
    // it rounded to two decimals (Spot::APPROX_LOCATION_PRECISION).
    // (Digits 1-4 only, so rounding to five places never carries.)
    const tail = [...run.slice(-3)].map((digit) => (Number(digit) % 4) + 1).join('');
    const exact = { lat: `27.123${tail}`, long: `-82.654${tail}` };
    const fuzzed = { lat: '27.12', long: '-82.65' };
    const leaks = [exact.lat.slice(0, 7), exact.long.slice(0, 8)];
    const expectNoTrace = async (page: Page, where: string) => {
      const html = await page.content();
      expect(html, `${where} must not name the spot`).not.toContain(name);
      for (const leak of leaks) expect(html, `${where} must not carry exact coordinates`).not.toContain(leak);
    };

    // Create it, private (the default), through the inline form on the Spots page.
    await navigate(owner, testInfo, '/spots');
    await owner.getByRole('link', { name: /new spot/i }).first().click();
    await typeInto(owner, '#spot_name', name);
    await typeInto(owner, '#spot_text', 'Deep outside bend, fish it on a falling tide.');
    // The pin is normally set by clicking the Google map, which needs a key the
    // CI app does not have; the read-only coordinate fields are filled directly.
    await owner.locator('#spot_lat').evaluate((field: HTMLInputElement, value) => { field.value = value; }, exact.lat);
    await owner.locator('#spot_long').evaluate((field: HTMLInputElement, value) => { field.value = value; }, exact.long);
    await owner.locator('form[action="/spots"] md-filled-button[type="submit"]').click();
    await expectFlash(owner, 'Spot was successfully created.');

    const card = owner.locator('.m3-spot-card').filter({ hasText: name });
    await expect(card).toBeVisible();
    const href = await card.locator('.m3-spot-card__title a').getAttribute('href');
    const spotPath = href as string;
    expect(spotPath).toMatch(/^\/spots\/\d+$/);

    // The geocoding job ran through the queue: the card gains its place name.
    await expect(async () => {
      await owner.goto('/spots');
      await expect(card.locator('.m3-spot-card__meta').first()).toContainText('Stubhaven, Florida', { timeout: 1_000 });
    }).toPass({ timeout: 30_000 });
    // The owner sees the exact pin, in the text and on the rendered map.
    await expect(card.locator('.m3-spot-card__coords')).toHaveText(`${exact.lat.slice(0, 8)}, ${exact.long.slice(0, 9)}`);
    await expect(card.locator('.m3-spot-map')).toHaveAttribute('data-map-lat-value', exact.lat);
    await expect(card.locator('.m3-spot-map')).toHaveAttribute('data-map-lng-value', exact.long);
    await expect(card.locator('.m3-spot-map')).toHaveClass(/leaflet-container/);
    await expect(card).toContainText('Private');

    // Private: another angler cannot open it and finds no trace of it anywhere.
    await viewer.goto(spotPath);
    await expect(viewer).toHaveURL(/\/spots$/);
    // Same answer as an id that does not exist.
    await expectFlash(viewer, 'Record not found');
    for (const path of ['/spots?tab=public', '/discover', '/feed', '/feed?type=public_spots',
      `/profiles/${anglers.owner.id}`, `/profiles/${anglers.owner.id}?type=spots`]) {
      await viewer.goto(path);
      await expectNoTrace(viewer, `${path} (private spot)`);
    }
    await visitor.goto('/fishing-spots');
    await expectNoTrace(visitor, 'the public directory (private spot)');
    const mapData = await visitor.request.get('/fishing-spots/map_data');
    expect(await mapData.text()).not.toContain(name);

    // Make it public.
    await owner.goto(spotPath);
    await owner.getByRole('link', { name: /edit/i }).first().click();
    const visibility = owner.locator('#spot_visibility');
    await chooseOption(visibility, visibility.locator('md-select-option[value="public_spot"]'));
    // Wait for the choice to land and the menu to be told to close. (`open`
    // turns false when the close animation starts, not when it ends. A Save
    // click during that animation was measured to submit all the same, and
    // while the closing menu still covers Save, Playwright waits it out: the
    // S2F-043 row in docs/test_reliability.md.) submitForm proves the click
    // started a submission, and fails right there, saying so, if it did not.
    await expect(visibility).toHaveJSProperty('value', 'public_spot');
    await expect(visibility.locator('md-menu')).toHaveJSProperty('open', false);
    await submitForm(owner, owner.locator('form md-filled-button[type="submit"]'));
    await expectFlash(owner, 'Spot was successfully updated.');

    // Public: the other angler now finds it, with the rounded location only.
    const expectFuzzedCard = async (page: Page, where: string) => {
      const seen = page.locator('.m3-spot-card').filter({ hasText: name });
      await expect(seen, where).toBeVisible();
      await expect(seen.locator('.m3-spot-card__coords')).toHaveText(`${fuzzed.lat}, ${fuzzed.long}`);
      await expect(seen.locator('.m3-spot-map')).toHaveAttribute('data-map-lat-value', fuzzed.lat);
      await expect(seen.locator('.m3-spot-map')).toHaveAttribute('data-map-lng-value', fuzzed.long);
      await expect(seen.getByRole('link', { name: /view on map/i }))
        .toHaveAttribute('href', new RegExp(`query=${fuzzed.lat},${fuzzed.long}$`));
      const html = await page.content();
      for (const leak of leaks) expect(html, `${where} must not carry exact coordinates`).not.toContain(leak);
    };
    await viewer.goto('/spots?tab=public');
    await expectFuzzedCard(viewer, 'Public Spots tab');
    await viewer.goto(spotPath);
    await expectFuzzedCard(viewer, 'spot page');
    await viewer.goto(`/profiles/${anglers.owner.id}?type=spots`);
    await expectFuzzedCard(viewer, "owner's profile");

    // Signed out: the crawlable page, the directory and the map feed are fuzzed too.
    // (The directory is cacheable for five minutes, so the visitor who looked a
    // moment ago reloads, which revalidates; a first-time visitor needs nothing.)
    await visitor.goto('/fishing-spots');
    await visitor.reload();
    await visitor.getByRole('link', { name }).first().click();
    await expect(visitor).toHaveURL(/\/fishing-spots\/[\w-]+$/);
    const publicUrl = new URL(visitor.url()).pathname;
    await expect(visitor.locator('.m3-public-spot__coords')).toContainText(`Approximate area: ${fuzzed.lat}, ${fuzzed.long}`);
    await expect(visitor.locator('.m3-public-spot__map')).toHaveAttribute('data-map-lat-value', fuzzed.lat);
    await expect(visitor.locator('.m3-public-spot__map')).toHaveAttribute('data-map-lng-value', fuzzed.long);
    for (const leak of leaks) expect(await visitor.content()).not.toContain(leak);
    const marker = ((await (await visitor.request.get('/fishing-spots/map_data')).json()) as
      { name: string; lat: number; lng: number }[]).find((entry) => entry.name === name);
    expect(marker).toMatchObject({ lat: Number(fuzzed.lat), lng: Number(fuzzed.long) });

    // The owner still sees the exact pin after a reload.
    await owner.goto(spotPath);
    await expect(owner.locator('.m3-spot-map').first()).toHaveAttribute('data-map-lat-value', exact.lat);
    await expect(owner.locator('.m3-spot-card').first()).toContainText('Public');

    // Delete: gone for the owner, the other angler and the public page.
    await owner.getByRole('link', { name: /edit/i }).first().click();
    // S2F-210 (delete_confirm): the link asks first; this journey accepts.
    await answerDeleteConfirm(owner, owner.getByRole('link', { name: /delete .* fishing spot/i }), 'accept');
    await expectFlash(owner, 'Spot was successfully destroyed.');
    await owner.goto('/spots');
    await expect(owner.locator('.m3-spot-card').filter({ hasText: name })).toHaveCount(0);
    await viewer.goto(spotPath);
    await expectFlash(viewer, 'Record not found');
    expect((await visitor.request.get(publicUrl)).status()).toBe(404);
  });

  // The spots journey above, made as hard as CI can make it (S2F-043): the
  // CPU slowed four times, the visibility select at the very bottom of the
  // viewport (its menu then opens upwards), and Save clicked the moment the
  // waits allow. On 2026-12-14 that Save click submitted nothing.
  test('spots: Save straight after choosing a visibility submits the form even when the menu is still closing',
    async ({ browser }, testInfo) => {
      const run = runId(testInfo);
      const { anglers } = await seedAnglers(run, [{ key: 'owner' }, { key: 'viewer' }]);
      const name = `Quick Save ${run}`;
      const { id } = await backdoor<{ id: number }>('spot', {
        user_id: anglers.owner.id, name, lat: '27.12345', long: '-82.65432', visibility: 'private_spot',
        city: 'Stubhaven', state: 'Florida',
      });
      const owner = await signedInPage(browser, anglers.owner);
      await owner.goto(`/spots/${id}/edit`);
      const visibility = owner.locator('#spot_visibility');
      await visibility.evaluate(async (element) => {
        await customElements.whenDefined(element.localName);
        const { bottom } = element.getBoundingClientRect();
        window.scrollBy(0, bottom - window.innerHeight + 2);
      });
      const cdp = await owner.context().newCDPSession(owner);
      await cdp.send('Emulation.setCPUThrottlingRate', { rate: 4 });

      await chooseOption(visibility, visibility.locator('md-select-option[value="public_spot"]'));
      await expect(visibility).toHaveJSProperty('value', 'public_spot');
      await expect(visibility.locator('md-menu')).toHaveJSProperty('open', false);
      await submitForm(owner, owner.locator('form md-filled-button[type="submit"]'));
      await expectFlash(owner, 'Spot was successfully updated.');
      await cdp.send('Emulation.setCPUThrottlingRate', { rate: 1 });

      // Saved for real: another angler now finds it, rounded.
      const viewer = await signedInPage(browser, anglers.viewer);
      await viewer.goto(`/spots/${id}`);
      const seen = viewer.locator('.m3-spot-card').filter({ hasText: name });
      await expect(seen).toBeVisible();
      await expect(seen.locator('.m3-spot-card__coords')).toHaveText('27.12, -82.65');
    });

  // S2F-083: a scouting pin is marked "Want to try" on the spot form, wears a
  // chip on the owner's own card and page, and is the only spot the "Want to
  // try" filter lists; unticking it on edit takes it off the list. Nobody
  // else sees the mark. (The CI e2e app runs RAILS_ENV=test, where the
  // want_to_try_spots flag is on.)
  test('want to try: mark a spot from home and filter my list', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }, { key: 'viewer' }]);
    const proven = `Proven Pier ${run}`;
    await backdoor('spot', { user_id: anglers.owner.id, name: proven, lat: '27.2', long: '-82.7',
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const owner = await signedInPage(browser, anglers.owner);
    const name = `Satellite Cove ${run}`;

    await navigate(owner, testInfo, '/spots');
    await owner.getByRole('link', { name: /new spot/i }).first().click();
    await typeInto(owner, '#spot_name', name);
    await owner.locator('#spot_lat').evaluate((field: HTMLInputElement) => { field.value = '27.31'; });
    await owner.locator('#spot_long').evaluate((field: HTMLInputElement) => { field.value = '-82.41'; });
    // Public, so the other angler can look for the mark too.
    const visibility = owner.locator('#spot_visibility');
    await chooseOption(visibility, visibility.locator('md-select-option[value="public_spot"]'));
    await expect(visibility).toHaveJSProperty('value', 'public_spot');
    await expect(visibility.locator('md-menu')).toHaveJSProperty('open', false);
    const box = owner.locator('md-checkbox[name="spot[want_to_try]"]');
    await owner.locator('label.m3-checkbox-row', { hasText: "Haven't fished it yet (want to try)" }).click();
    await expect(box).toHaveJSProperty('checked', true);
    await submitForm(owner, owner.locator('form[action="/spots"] md-filled-button[type="submit"]'));
    await expectFlash(owner, 'Spot was successfully created.');

    const chip = (card: Locator) => card.locator('.m3-chip', { hasText: 'Want to try' });
    const card = owner.locator('.m3-spot-card').filter({ hasText: name });
    await expect(chip(card)).toBeVisible();
    await expect(chip(owner.locator('.m3-spot-card').filter({ hasText: proven }))).toHaveCount(0);
    const spotPath = (await card.locator('.m3-spot-card__title a').getAttribute('href')) as string;
    await owner.goto(spotPath);
    await expect(chip(owner.locator('.m3-spot-card').first())).toBeVisible();

    // The filter lists only the marked spot; "All" brings the rest back.
    await owner.goto('/spots');
    await owner.locator('a.m3-chip', { hasText: 'Want to try' }).click();
    await expect(owner).toHaveURL(/\/spots\?filter=want_to_try$/);
    await expect(owner.locator('a.m3-chip[aria-current="true"]')).toContainText('Want to try');
    await expect(owner.locator('.m3-spot-card').filter({ hasText: name })).toBeVisible();
    await expect(owner.locator('.m3-spot-card').filter({ hasText: proven })).toHaveCount(0);
    await owner.locator('a.m3-chip', { hasText: 'All' }).click();
    await expect(owner).toHaveURL(/\/spots$/);
    await expect(owner.locator('.m3-spot-card').filter({ hasText: proven })).toBeVisible();

    // Another angler sees the public spot, never the mark.
    const viewer = await signedInPage(browser, anglers.viewer);
    await viewer.goto(spotPath);
    await expect(viewer.locator('.m3-spot-card').filter({ hasText: name })).toBeVisible();
    expect(await viewer.content()).not.toMatch(/want.to.try/i);

    // Untick on edit: the chip goes, and so does the spot from the filter.
    await owner.goto(spotPath);
    await owner.getByRole('link', { name: /edit/i }).first().click();
    await expect(box).toHaveJSProperty('checked', true);
    await owner.locator('label.m3-checkbox-row', { hasText: "Haven't fished it yet (want to try)" }).click();
    await expect(box).toHaveJSProperty('checked', false);
    await submitForm(owner, owner.locator('form md-filled-button[type="submit"]'));
    await expectFlash(owner, 'Spot was successfully updated.');
    await owner.goto(spotPath);
    await expect(owner.locator('.m3-spot-card').filter({ hasText: name })).toBeVisible();
    await expect(chip(owner.locator('.m3-spot-card').first())).toHaveCount(0);
    await owner.goto('/spots?filter=want_to_try');
    await expect(owner.locator('.m3-spot-card')).toHaveCount(0);
    await expect(owner.locator('#want_to_try_empty')).toContainText('No want-to-try spots yet.');
    await expect(owner.locator('#want_to_try_empty').getByRole('link', { name: /new spot/i })).toBeVisible();
  });

  // S2F-084: the first catch logged at a spot from the "Want to try" list
  // takes it off the list and the confirmation says so.
  test('want to try: the first catch at a listed spot clears it', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const name = `Scout Flat ${run}`;
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name, lat: 28.2, long: -81.2,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const angler = await signedInPage(browser, anglers.angler);
    const chip = (card: Locator) => card.locator('.m3-chip', { hasText: 'Want to try' });

    // Mark it on the spot form.
    await navigate(angler, testInfo, '/spots');
    await angler.goto(`/spots/${spot.id}/edit`);
    const box = angler.locator('md-checkbox[name="spot[want_to_try]"]');
    await angler.locator('label.m3-checkbox-row', { hasText: "Haven't fished it yet (want to try)" }).click();
    await expect(box).toHaveJSProperty('checked', true);
    await submitForm(angler, angler.locator('form md-filled-button[type="submit"]'));
    await expectFlash(angler, 'Spot was successfully updated.');
    await angler.goto('/spots?filter=want_to_try');
    await expect(chip(angler.locator('.m3-spot-card').filter({ hasText: name }))).toBeVisible();

    // Log a catch there.
    await angler.goto('/catches/new');
    const select = angler.locator('md-outlined-select[name="catch[spot_id]"]');
    await chooseOption(select, select.locator('md-select-option').filter({ hasText: name }));
    await expect(select).toHaveJSProperty('value', String(spot.id));
    const picker = angler.locator('.m3-combobox');
    await picker.locator('md-outlined-text-field').click();
    await picker.locator('md-outlined-text-field').pressSequentially(species);
    await picker.locator('[role="option"]').filter({ hasText: species }).click();
    await submitForm(angler, angler.locator('form[action="/catches"] md-filled-button[type="submit"]'));
    await expectFlash(angler, 'Catch was successfully logged. First catch at a spot from your list!');

    // Off the list: no chip on the card, nothing under the filter.
    await angler.goto('/spots');
    const card = angler.locator('.m3-spot-card').filter({ hasText: name });
    await expect(card).toBeVisible();
    await expect(chip(card)).toHaveCount(0);
    await angler.goto('/spots?filter=want_to_try');
    await expect(angler.locator('.m3-spot-card')).toHaveCount(0);
    await expect(angler.locator('#want_to_try_empty')).toContainText('No want-to-try spots yet.');
  });

  // S2F-084 criterion 4: in bite mode the first fish at a listed spot clears
  // the mark and the last-action line says so; later fish and Undo do not
  // touch the list again.
  test('want to try: the first bite-mode fish at a listed spot clears it', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const name = `Scout Bend ${run}`;
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name, lat: 28.3, long: -81.4,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const angler = await signedInPage(browser, anglers.angler);

    // Mark it on the spot form.
    await navigate(angler, testInfo, '/spots');
    await angler.goto(`/spots/${spot.id}/edit`);
    const box = angler.locator('md-checkbox[name="spot[want_to_try]"]');
    await angler.locator('label.m3-checkbox-row', { hasText: "Haven't fished it yet (want to try)" }).click();
    await expect(box).toHaveJSProperty('checked', true);
    await submitForm(angler, angler.locator('form md-filled-button[type="submit"]'));
    await expectFlash(angler, 'Spot was successfully updated.');
    await angler.goto('/spots?filter=want_to_try');
    await expect(angler.locator('.m3-spot-card').filter({ hasText: name })).toBeVisible();

    // Bite mode from the spot page; the first fish takes it off the list.
    await angler.goto(`/spots/${spot.id}`);
    await angler.getByRole('link', { name: /bite mode/i }).click();
    await expect(angler).toHaveURL(new RegExp(`/catches/bite\\?spot_id=${spot.id}`));
    const tally = angler.locator('#bite_tally');
    const lastAction = tally.locator('.m3-bite-mode__last-action');
    await angler.locator('.m3-bite-mode__species').getByRole('button', { name: 'Largemouth Bass' }).click();
    await expect(tally).toContainText('1 Largemouth Bass this session');
    await expect(lastAction).toHaveText('Logged Largemouth Bass. First catch at a spot from your list!');

    // A later fish says only what it logged.
    await angler.locator('.m3-bite-mode__other summary').click();
    await angler.locator('.m3-bite-mode__other select[name="fish_id"]').selectOption({ label: species });
    await angler.locator('.m3-bite-mode__other').getByRole('button', { name: 'Log' }).click();
    await expect(tally).toContainText(`1 Largemouth Bass, 1 ${species} this session`);
    await expect(lastAction).toHaveText(`Logged ${species}.`);

    // Undo both: the catches go, the mark does not come back.
    await angler.getByRole('button', { name: /undo last/i }).click();
    await expect(tally).toContainText('1 Largemouth Bass this session');
    await angler.getByRole('button', { name: /undo last/i }).click();
    await expect(tally).toContainText('No fish yet this session');
    await angler.goto('/spots?filter=want_to_try');
    await expect(angler.locator('.m3-spot-card')).toHaveCount(0);
    await expect(angler.locator('#want_to_try_empty')).toContainText('No want-to-try spots yet.');
  });

  // Mark Spot leads into bite mode (flag mark_spot_bite_mode). The position is
  // the browser's own, as on a phone, in open water away from seeded spots.
  test('mark spot: a new spot offers bite mode, and marking there again offers the saved one', async ({ browser }, testInfo) => {
    const { anglers } = await seedAnglers(runId(testInfo), [{ key: 'angler' }]);
    const angler = await signedInPage(browser, anglers.angler);
    await angler.context().grantPermissions(['geolocation']);
    await angler.context().setGeolocation({ latitude: 27.6512, longitude: -82.6021 });
    const markSpot = angler.locator('.m3-fab--mark-spot');

    await angler.goto('/spots');
    await markSpot.click();
    await expect(angler).toHaveURL(/\/spots\/\d+$/);
    const savedUrl = angler.url();
    await angler.getByRole('link', { name: 'Fish on? Start bite mode' }).click();
    await expect(angler).toHaveURL(/\/catches\/bite\?spot_id=\d+$/);

    // A few steps away (about 30 meters) the saved spot is offered instead.
    await angler.context().setGeolocation({ latitude: 27.6515, longitude: -82.6021 });
    await angler.goto('/spots');
    await markSpot.click();
    await expect(angler).toHaveURL(savedUrl);
    const offer = angler.locator('#marked_near');
    await expect(offer).toContainText('You already saved a spot here');
    await expect(offer.getByRole('link', { name: 'Start bite mode' })).toBeVisible();

    // A second spot is still one tap away.
    await offer.getByRole('button', { name: 'Mark a new spot' }).click();
    await expect(angler.getByText('Spot marked! Give it a name')).toBeVisible();
    expect(angler.url()).not.toBe(savedUrl);
  });

  test('trips: create with spots, no emails field, only the creator can delete', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'creator' }, { key: 'member' }]);
    const spots = [`Trip Spot One ${run}`, `Trip Spot Two ${run}`];
    for (const [index, name] of spots.entries()) {
      await backdoor('spot', { user_id: anglers.creator.id, name, lat: 28.5 + index / 10, long: -81.4, visibility: 'private_spot',
        city: 'Stubhaven', state: 'Florida' });
    }
    const tripName = `Weekend Run ${run}`;
    const creator = await signedInPage(browser, anglers.creator);

    await navigate(creator, testInfo, '/trips');
    await creator.getByRole('link', { name: /trip/i }).filter({ hasText: /new|create|plan/i }).first().click();
    await typeInto(creator, '#trip_name', tripName);
    await pickTripDate(creator, 'start_date', daysFrom(new Date(), 7));
    await pickTripDate(creator, 'end_date', daysFrom(new Date(), 9));
    const chooseSpot = async (row: number, name: string) => {
      const select = creator.locator('.nested-form-wrapper md-outlined-select').nth(row);
      await chooseOption(select, select.locator('md-select-option').filter({ hasText: name }));
    };
    await chooseSpot(0, spots[0]);
    await creator.getByRole('button', { name: /add spot/i }).click();
    await chooseSpot(1, spots[1]);
    // The Emails field and its invite promise are gone for everyone (S2F-072).
    await expect(creator.locator('#trip_emails')).toHaveCount(0);
    await expect(creator.getByText(/receive an invite/i)).toHaveCount(0);
    await creator.locator('form[action="/trips"] md-filled-button[type="submit"]').click();
    await expectFlash(creator, 'Trip was successfully created.');

    // Durable: the trip and both spots are there after a reload.
    await creator.goto('/trips');
    const tripCard = creator.locator('turbo-frame[id^="trip_"]').filter({ hasText: tripName });
    await expect(tripCard).toBeVisible();
    for (const name of spots) await expect(tripCard).toContainText(name);
    await tripCard.getByRole('link', { name: tripName }).click();
    await expect(creator).toHaveURL(/\/trips\/\d+$/);
    const tripPath = new URL(creator.url()).pathname;

    // Creating a trip sends nobody anything.
    expect(await mailFor(anglers.creator.email)).toEqual([]);

    // A member who did not create the trip sees it but cannot delete it.
    await backdoor('trip_member', { name: tripName, member_id: anglers.member.id });
    const member = await signedInPage(browser, anglers.member);
    await member.goto(tripPath);
    await expect(member.getByText(tripName).first()).toBeVisible();
    await expect(member.getByRole('link', { name: /delete/i })).toHaveCount(0);
    // Even a hand-made request with the member's own valid session is refused.
    const forged = await member.evaluate(async (path) => {
      const token = (document.querySelector('meta[name="csrf-token"]') as HTMLMetaElement).content;
      const response = await fetch(path, { method: 'DELETE',
        headers: { 'X-CSRF-Token': token, Accept: 'text/vnd.turbo-stream.html' } });
      return { status: response.status, body: await response.text() };
    }, tripPath);
    expect(forged.status).toBe(403);
    expect(forged.body).toContain('Only the angler who created this trip can delete it.');
    await member.reload();
    await expect(member.getByText(tripName).first()).toBeVisible();
    // The trip starts 7 days out: its Forecast card only says when the forecast
    // appears, and nothing asked NWS about its spots.
    await expect(member.getByText(/The forecast shows up here from/)).toBeVisible();
    const tripPositions = (await stubCalls('nws')).map((call) => String(call.position ?? ''));
    expect(tripPositions.filter((position) => ['28.50,-81.40', '28.60,-81.40'].includes(position))).toEqual([]);

    // The creator can.
    await creator.reload();
    // S2F-210 (delete_confirm): the link asks first; this journey accepts.
    await answerDeleteConfirm(creator, creator.getByRole('link', { name: /delete .* trip/i }), 'accept');
    await expectFlash(creator, 'Trip was successfully destroyed.');
    await creator.goto('/trips');
    await expect(creator.getByText(tripName)).toHaveCount(0);
    await member.goto(tripPath);
    await expectFlash(member, 'Record not found');
  });

  test('trips: dates that cross into the next year save, on a phone too', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'creator' }]);
    const spot = `Year End Spot ${run}`;
    await backdoor('spot', { user_id: anglers.creator.id, name: spot, lat: 28.7, long: -81.4, visibility: 'private_spot',
      city: 'Stubhaven', state: 'Florida' });
    const tripName = `New Year Run ${run}`;
    const creator = await signedInPage(browser, anglers.creator);
    // The browser believes it is Dec 30 of this year, whatever day CI runs on,
    // so the trip always runs from this year into the next.
    const year = new Date().getFullYear();
    const today = new Date(year, 11, 30, 10, 0);
    await creator.clock.setFixedTime(today);

    await navigate(creator, testInfo, '/trips');
    await creator.getByRole('link', { name: /trip/i }).filter({ hasText: /new|create|plan/i }).first().click();
    await typeInto(creator, '#trip_name', tripName);
    await pickTripDate(creator, 'start_date', daysFrom(today, 1));
    await pickTripDate(creator, 'end_date', daysFrom(today, 3));
    const select = creator.locator('.nested-form-wrapper md-outlined-select').first();
    await chooseOption(select, select.locator('md-select-option').filter({ hasText: spot }));
    await creator.locator('form[action="/trips"] md-filled-button[type="submit"]').click();
    await expectFlash(creator, 'Trip was successfully created.');

    // Both dates were saved, either side of New Year.
    await creator.goto('/trips');
    await creator.locator('turbo-frame[id^="trip_"]').filter({ hasText: tripName }).getByRole('link', { name: tripName }).click();
    await expect(creator).toHaveURL(/\/trips\/\d+$/);
    await expect(creator.getByText(`Start Date: ${year}-12-31 09:00`)).toBeVisible();
    await expect(creator.getByText(`End Date: ${year + 1}-01-02 09:00`)).toBeVisible();
  });

  test('trip forecast: members see wind, gusts and rain for each trip spot', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'creator' }, { key: 'member' }]);
    // A US spot at an exact position unique to this run (so no earlier run's
    // cached NWS answer hides this run's call), and one south of the equator,
    // which the NWS stand-in answers "outside coverage". Digits 1-4 in the
    // third and fourth places only, so rounding to two decimals never carries.
    const digits = [...run.slice(-4)].map((digit) => (Number(digit) % 4) + 1);
    const exact = { lat: `28.${digits[0]}${digits[1]}2345`, long: `-81.${digits[2]}${digits[3]}2345` };
    const rounded = `${exact.lat.slice(0, 5)},${exact.long.slice(0, 6)}`;
    const us = `Forecast Lake ${run}`;
    const abroad = `Harbour Mouth ${run}`;
    await backdoor('spot', { user_id: anglers.creator.id, name: us, lat: exact.lat, long: exact.long,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    await backdoor('spot', { user_id: anglers.creator.id, name: abroad, lat: -33.86, long: 151.21,
      visibility: 'private_spot', city: 'Sydney', state: 'New South Wales' });
    const tripName = `Forecast Weekend ${run}`;
    const trip = await backdoor<{ id: number }>('trip', { name: tripName, creator_id: anglers.creator.id,
      spots: [us, abroad], start_in_days: 0, end_in_days: 1 });
    await backdoor('trip_member', { name: tripName, member_id: anglers.member.id });

    const member = await signedInPage(browser, anglers.member);
    await member.goto(`/trips/${trip.id}`);
    const card = member.locator('.trip-forecast');
    await expect(card.getByText('Forecast', { exact: true })).toBeVisible();
    // The lazy frame fills in once the card is on screen.
    await card.scrollIntoViewIfNeeded();
    const frame = card.locator('turbo-frame#trip_forecast');
    const lake = frame.locator('.trip-forecast__spot').filter({ hasText: us });
    const harbour = frame.locator('.trip-forecast__spot').filter({ hasText: abroad });
    await expect(lake.locator('li').first()).toContainText('68°F · NW 10 to 15 mph, gusts to 25 mph');
    // Today and tomorrow: two periods each.
    await expect(lake.locator('li')).toHaveCount(4);
    // The second period has no rain chance, so no "% rain" part.
    await expect(lake.locator('li').nth(1)).toContainText(': 51°F · NW 10 to 15 mph · Mostly Clear');
    await expect(lake.locator('li').nth(2)).toContainText('% rain');
    await expect(harbour).toContainText('Forecast unavailable');
    await expect(harbour.locator('li')).toHaveCount(0);
    await expect(frame).toContainText('Forecast from the National Weather Service');
    await expectNoBrokenFrame(member);

    // Only the two-decimal position went to NWS. The page holds no exact
    // position (the spot cards show the member the rounded one, as before), and
    // the forecast frame holds none at all.
    const positions = (await stubCalls('nws')).map((call) => String(call.position ?? ''));
    expect(positions).toContain(rounded);
    expect(positions.join(' ')).not.toContain(exact.lat.slice(0, 7));
    expect(positions.join(' ')).not.toContain(exact.long.slice(0, 8));
    const html = await member.content();
    for (const trace of [exact.lat.slice(0, 7), exact.long.slice(0, 8)]) {
      expect(html, 'the trip page must not carry the exact spot position').not.toContain(trace);
    }
    const frameHtml = await frame.innerHTML();
    for (const trace of [exact.lat.slice(0, 5), exact.long.slice(1, 6)]) {
      expect(frameHtml, 'the forecast must not carry a spot position').not.toContain(trace);
    }
  });

  test('logbook: a private catch stays private, a public one reaches the feed and Trophy Case, photos are moderated', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run,
      [{ key: 'angler' }, { key: 'crew', follows: ['angler'] }, { key: 'moderator', admin: true }], { fish: true });
    const species = (fish as { name: string }).name;
    const angler = await signedInPage(browser, anglers.angler);
    const crew = await signedInPage(browser, anglers.crew);

    const logCatch = (options: { photo: Buffer; weight: string; length: string; notes: string; share: boolean }) =>
      logCatchThroughForm(angler, testInfo, { species, ...options });
    // The job sends moderation a stripped JPEG, not the uploaded bytes, so a
    // photo is recognised by its pixel size: a width unique to this run (well
    // under the 2048 px the app downscales to) and its own height.
    const width = 64 + (Number(run) % 1900);
    const moderated = async (size: { width: number; height: number }, since: number, unsafe: boolean) => {
      await expect.poll(async () => (await stubCalls('moderation')).some((call) => Number(call.at) >= since
        && call.jpeg === true && call.width === size.width && call.height === size.height && call.unsafe === unsafe),
      { message: `the moderation job sent this ${size.width}x${size.height} photo as a JPEG for screening`, timeout: 30_000 }).toBe(true);
    };

    // A private catch with a photo.
    const size = { width, height: 32 };
    const photo = pngFixture(`catch ${run}`, [30, 120, 200], size);
    const notes = `Private notes ${run}`;
    const uploadedAt = Date.now();
    const catchPath = await logCatch({ photo, weight: '6.5', length: '21', notes, share: false });
    await moderated(size, uploadedAt, false);

    await angler.goto('/catches');
    const mine = angler.locator('turbo-frame[id^="catch_"]').filter({ hasText: notes });
    await expect(mine.locator('img').first()).toBeVisible();
    await expect.poll(() => mine.locator('img').first().evaluate((img: HTMLImageElement) => img.complete && img.naturalWidth > 0)).toBe(true);

    // Private: nothing of it for a follower, in the feed, the Trophy Case, the profile or by URL.
    for (const path of ['/feed', '/feed?type=catches', '/trophies', '/discover', `/profiles/${anglers.angler.id}?type=catches`]) {
      await crew.goto(path);
      expect(await crew.content(), `${path} must not show a private catch`).not.toContain(species);
    }
    await crew.goto(catchPath);
    // Same answer as an id that does not exist.
    await expect(crew).toHaveURL(/\/spots$/);
    await expectFlash(crew, 'Record not found');

    // Share it.
    await angler.goto(catchPath);
    await angler.getByRole('link', { name: /edit/i }).first().click();
    await angler.locator('md-checkbox[name="catch[public]"]').click();
    await angler.locator('form md-filled-button[type="submit"]').click();
    await expectFlash(angler, 'Catch was successfully updated.');

    // Public: in the follower's feed, with the photo, and holding both species records.
    await crew.goto('/feed?type=catches');
    const shared = crew.locator('.m3-spot-card').filter({ hasText: species }).first();
    await expect(shared).toBeVisible();
    await expect(shared).toContainText(anglers.angler.name);
    await expect(shared.locator('img[alt]').last()).toBeVisible();
    await crew.goto('/trophies');
    const trophies = crew.locator('.m3-trophy-card').filter({ hasText: species });
    await expect(trophies).toHaveCount(2);
    await expect(trophies.filter({ hasText: 'Longest' })).toContainText('21');
    await expect(trophies.filter({ hasText: 'Heaviest' })).toContainText('6.5');
    await expect(trophies.first()).toContainText(anglers.angler.name);
    await crew.goto(catchPath);
    await expect(crew.locator('.m3-spot-card').filter({ hasText: species })).toBeVisible();

    // A photo the screening flags: the catch is pulled for review on its own,
    // through the queue, and its angler is told by mail.
    const flaggedNotes = `Flagged notes ${run}`;
    const flaggedSize = { width, height: UNSAFE_PHOTO_HEIGHT };
    const flaggedPhoto = pngFixture(`flagged ${run}`, [200, 40, 40], flaggedSize);
    const flaggedAt = Date.now();
    const flaggedPath = await logCatch({ photo: flaggedPhoto, weight: '9.9', length: '30', notes: flaggedNotes, share: true });
    await moderated(flaggedSize, flaggedAt, true);
    await waitForMail(anglers.angler.email, /is under review/i);
    await crew.goto(flaggedPath);
    await expect(crew).toHaveURL(/\/catches$/);
    await expectFlash(crew, 'That catch is under review.');
    await crew.goto('/feed?type=catches');
    await expect(crew.locator('.m3-spot-card').filter({ hasText: species }).first()).toBeVisible();
    expect(await crew.content()).not.toContain(flaggedNotes);
    // Nor does the catch under review show as the species record in the Trophy Case.
    await crew.goto('/trophies');
    await expect(crew.locator('.m3-trophy-card').filter({ hasText: species }).filter({ hasText: '9.9' })).toHaveCount(0);
  });

  // S2F-166: an unticked md-checkbox sends nothing, so only a real browser
  // proves that unticking the box on the edit form takes a shared catch back.
  test('logbook: unticking share makes a shared catch private', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }, { key: 'crew', follows: ['angler'] }], { fish: true });
    const species = (fish as { name: string }).name;
    const angler = await signedInPage(browser, anglers.angler);
    const crew = await signedInPage(browser, anglers.crew);

    // Logged and shared: the follower sees it in the feed and by URL.
    const notes = `Taken back ${run}`;
    const photo = pngFixture(`taken back ${run}`, [90, 90, 200], { width: 48, height: 40 });
    const catchPath = await logCatchThroughForm(angler, testInfo, { species, photo, weight: '3.1', length: '16', notes, share: true });
    const inFeed = crew.locator('.m3-spot-card').filter({ hasText: species });
    await crew.goto('/feed?type=catches');
    await expect(inFeed.first()).toBeVisible();
    await crew.goto(catchPath);
    await expect(inFeed.first()).toBeVisible();

    // Untick the box on the edit form and save.
    await angler.goto(catchPath);
    await angler.getByRole('link', { name: /edit/i }).first().click();
    const share = angler.locator('md-checkbox[name="catch[public]"]');
    await expect(share).toHaveJSProperty('checked', true);
    await share.click();
    await expect(share).toHaveJSProperty('checked', false);
    await angler.locator('form md-filled-button[type="submit"]').click();
    await expectFlash(angler, 'Catch was successfully updated.');

    // Gone for the follower: the feed's list rendered without it, and its page
    // answers like an id that does not exist.
    await crew.goto('/feed?type=catches');
    await expect(crew.locator('#feed_items')).toBeAttached();
    await expect(inFeed).toHaveCount(0);
    await crew.goto(catchPath);
    await expect(crew).toHaveURL(/\/spots$/);
    await expectFlash(crew, 'Record not found');

    // Still in the angler's own logbook, and the box stays unticked.
    await angler.goto(catchPath);
    await expect(angler).toHaveURL(new RegExp(`${catchPath}$`));
    await angler.getByRole('link', { name: /edit/i }).first().click();
    await expect(share).toHaveJSProperty('checked', false);
  });

  test('social: link post, like, comment, follow, report, block', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'author' }, { key: 'fan' }]);
    const keptBody = `Kept post ${run}`;
    const reportedBody = `Reported post ${run}`;
    const kept = await backdoor<{ id: number }>('post', { user_id: anglers.author.id, body: keptBody });
    const reported = await backdoor<{ id: number }>('post', { user_id: anglers.author.id, body: reportedBody });
    const fan = await signedInPage(browser, anglers.fan);
    const author = await signedInPage(browser, anglers.author);
    const authorProfile = `/profiles/${anglers.author.id}`;

    // Post with a link. The card renders at once and subscribes over Action Cable.
    const subscribed = new Promise<void>((resolve) => {
      fan.on('websocket', (socket) => socket.on('framereceived', (frame) => {
        if (String(frame.payload).includes('confirm_subscription')) resolve();
      }));
    });
    const linkBody = `Link post ${run}`;
    await fan.locator('.m3-composer__trigger').click();
    await typeInto(fan, '#post_body', linkBody);
    await typeInto(fan, '#post_link_url', `https://tackle-${run}.invalid/review`);
    await fan.locator('#post_composer md-filled-button[type="submit"]').click();
    const linkPost = fan.locator('.m3-post-card').filter({ hasText: linkBody });
    await expect(linkPost).toBeVisible();
    await expect(linkPost.locator('.m3-post-card__link-card')).toContainText('Loading preview');
    const linkPostId = ((await fan.locator('turbo-frame[id^="post_"]').filter({ hasText: linkBody }).getAttribute('id')) as string)
      .replace('post_', '');
    // The preview arrives as a broadcast (from another process, through Redis)
    // and replaces the placeholder with no reload.
    await subscribed;
    await backdoor('link_preview', { post_id: Number(linkPostId), title: `Tackle review ${run}`, description: 'Stubbed preview' });
    await expect(linkPost.locator('.m3-post-card__link-title')).toHaveText(`Tackle review ${run}`);
    await fan.reload();
    await expect(linkPost.locator('.m3-post-card__link-title')).toHaveText(`Tackle review ${run}`);

    // Like and comment on another angler's post.
    await fan.goto(authorProfile);
    const keptCard = fan.locator('.m3-post-card').filter({ hasText: keptBody });
    await keptCard.getByRole('button', { name: /^Like,/ }).click();
    await expect(keptCard.getByRole('button', { name: /^Unlike,/ })).toContainText('1');
    const comment = `Nice one ${run}`;
    await typeInto(fan, `#comment_body_post_${kept.id}`, comment);
    await keptCard.locator('.m3-comments__form md-filled-button[type="submit"]').click();
    await expect(keptCard.locator('.m3-comment').filter({ hasText: comment })).toBeVisible();
    await expectNoBrokenFrame(fan);
    await fan.reload();
    await expect(keptCard.getByRole('button', { name: /^Unlike,/ })).toContainText('1');
    await expect(keptCard.locator('.m3-comment').filter({ hasText: comment })).toBeVisible();
    // The author hears about the comment by mail, sent from the queue.
    await waitForMail(anglers.author.email, /commented on your post/i);

    // Delete the comment again.
    fan.once('dialog', (dialog) => dialog.accept());
    await keptCard.locator('.m3-comment').filter({ hasText: comment }).getByRole('button', { name: 'Delete comment' }).click();
    await expect(keptCard.locator('.m3-comment').filter({ hasText: comment })).toHaveCount(0);
    await fan.reload();
    await expect(keptCard).toBeVisible();
    await expect(keptCard.locator('.m3-comment').filter({ hasText: comment })).toHaveCount(0);

    // A comment that stays: the author sees it on their feed card and on the
    // post page, until the fan blocks them (S2F-211, checked after the block).
    const keptComment = `Tight lines ${run}`;
    await typeInto(fan, `#comment_body_post_${kept.id}`, keptComment);
    await keptCard.locator('.m3-comments__form md-filled-button[type="submit"]').click();
    await expect(keptCard.locator('.m3-comment').filter({ hasText: keptComment })).toBeVisible();
    const commentPages = ['/feed?type=posts', `/posts/${kept.id}`];
    for (const path of commentPages) {
      await author.goto(path);
      await expect(author.locator('.m3-post-card').filter({ hasText: keptBody }).first()).toBeVisible();
      await expect(author.locator('.m3-comment').filter({ hasText: keptComment }), `${path} shows the fan's comment`).not.toHaveCount(0);
    }

    // Follow: the author's posts join the feed; unfollow: they leave it.
    await fan.locator('.m3-profile-header').getByRole('button', { name: /^(person_add\s*)?follow$/i }).click();
    await expect(fan.locator('.m3-profile-header').getByRole('button', { name: /following/i })).toBeVisible();
    await waitForMail(anglers.author.email, /first follower/i);
    await fan.goto('/feed?type=posts');
    await expect(fan.locator('.m3-post-card').filter({ hasText: keptBody })).toBeVisible();
    await fan.goto(authorProfile);
    await expect(fan.locator('.m3-profile-header')).toContainText('1 followers');
    await fan.locator('.m3-profile-header').getByRole('button', { name: /following/i }).click();
    await expect(fan.locator('.m3-profile-header').getByRole('button', { name: /^(person_add\s*)?follow$/i })).toBeVisible();
    await fan.goto('/feed?type=posts');
    await expect(fan.locator('.m3-post-card').filter({ hasText: keptBody })).toHaveCount(0);
    await fan.goto(authorProfile);
    await expect(fan.locator('.m3-profile-header')).toContainText('0 followers');

    // Report: the post leaves the page at once and stays hidden.
    const reportedCard = fan.locator('.m3-post-card').filter({ hasText: reportedBody });
    await reportedCard.locator('summary.m3-report-btn').click();
    await reportedCard.locator('select.m3-report__select').selectOption('Spam');
    await reportedCard.getByRole('button', { name: /submit report/i }).click();
    await expect(reportedCard).toHaveCount(0);
    await expectFlash(fan, /reported and hidden while we review it/i);
    await fan.reload();
    await expect(fan.locator('.m3-post-card').filter({ hasText: keptBody })).toBeVisible();
    await expect(reportedCard).toHaveCount(0);
    await fan.goto(`/posts/${reported.id}`);
    await expectFlash(fan, 'That post is under review.');
    await fan.goto('/discover');
    expect(await fan.content()).not.toContain(reportedBody);
    await waitForMail(anglers.author.email, /is under review/i);

    // Block: the author's profile and content disappear for the blocker...
    await fan.goto(authorProfile);
    fan.once('dialog', (dialog) => dialog.accept());
    await fan.locator('.m3-profile-header').getByRole('button', { name: /block/i }).click();
    await expectFlash(fan, /is blocked/i);
    await expect(fan.getByText("You've blocked this angler, so their activity is hidden.")).toBeVisible();
    await expect(fan.locator('.m3-post-card')).toHaveCount(0);
    for (const path of ['/feed', '/feed?type=posts', '/discover', '/profiles']) {
      await fan.goto(path);
      const html = await fan.content();
      expect(html, `${path} must hide a blocked angler's post`).not.toContain(keptBody);
      expect(html, `${path} must hide a blocked angler`).not.toContain(anglers.author.name);
    }
    await fan.goto(`/posts/${kept.id}`);
    await expectFlash(fan, 'Record not found');

    // ...and the blocker disappears for the blocked angler, who cannot interact.
    await author.goto(`/profiles/${anglers.fan.id}`);
    await expectFlash(author, 'Record not found');
    await author.goto(`/posts/${linkPostId}`);
    await expectFlash(author, 'Record not found');
    // The blocker's comment is gone from the author's own post, on the feed
    // card and on the post page (the card itself is still there).
    for (const path of commentPages) {
      await author.goto(path);
      await expect(author.locator('.m3-post-card').filter({ hasText: keptBody }).first()).toBeVisible();
      expect(await author.content(), `${path} must hide the blocker's comment`).not.toContain(keptComment);
    }
    for (const path of ['/discover', '/profiles']) {
      await author.goto(path);
      const html = await author.content();
      expect(html, `${path} must hide the blocker's post`).not.toContain(linkBody);
      expect(html, `${path} must hide the blocker`).not.toContain(anglers.fan.name);
    }
    const forged = await author.evaluate(async ({ fanId, postId }) => {
      const token = (document.querySelector('meta[name="csrf-token"]') as HTMLMetaElement).content;
      const send = (url: string, body?: string) => fetch(url, { method: 'POST', body,
        headers: { 'X-CSRF-Token': token, Accept: 'text/vnd.turbo-stream.html', 'Content-Type': 'application/x-www-form-urlencoded' } });
      await send(`/profiles/${fanId}/follow`);
      await send(`/likes?likeable_type=Post&likeable_id=${postId}`);
      await send(`/posts/${postId}/comments`, 'comment[body]=forced+through');
    }, { fanId: anglers.fan.id, postId: linkPostId });
    expect(forged).toBeUndefined();
    await fan.goto(`/profiles/${anglers.fan.id}`);
    await expect(fan.locator('.m3-profile-header')).toContainText('0 followers');
    const ownPost = fan.locator('.m3-post-card').filter({ hasText: linkBody });
    await expect(ownPost.locator('.m3-like-btn__count').first()).toHaveText('0');
    await expect(ownPost).not.toContainText('forced through');

    // Unblock restores the profile.
    await fan.goto(authorProfile);
    await fan.getByRole('button', { name: /unblock/i }).click();
    await expectFlash(fan, /is unblocked/i);
    await expect(fan.locator('.m3-post-card').filter({ hasText: keptBody })).toBeVisible();
  });

  // S2F-211: a trophy won at a public spot names the spot on its card until
  // the spot is reported. While the report waits for review the card shows the
  // redacted placeholder, to another angler and to the trophy's own angler.
  test('trophies: a reported public spot is redacted on its trophy card', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'angler' }, { key: 'crew' }, { key: 'reporter' }]);
    const spotName = `Trophy Point ${run}`;
    const city = `Marais ${run}`;
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: spotName, lat: '47.75',
      long: '-90.33', visibility: 'public_spot', city, state: 'Minnesota' });
    const trophy = await backdoor<{ id: number }>('trophy_catch', { user_id: anglers.angler.id, spot_id: spot.id, run });
    const crew = await signedInPage(browser, anglers.crew);
    const angler = await signedInPage(browser, anglers.angler);
    const spotLine = (page: Page) => page.locator('.m3-trophy-card .m3-trophy-card__spot');

    // Before any report the card names the spot and its town.
    await crew.goto(`/trophies/${trophy.id}`);
    await expect(spotLine(crew)).toContainText(spotName);
    await expect(spotLine(crew)).toContainText(city);

    await backdoor('report', { user_id: anglers.reporter.id, spot_id: spot.id, reason: `Wrong place ${run}` });

    for (const page of [crew, angler]) {
      await page.goto(`/trophies/${trophy.id}`);
      await expect(spotLine(page)).toContainText('Private spot');
      const html = await page.content();
      expect(html, 'a spot under review must not be named on its trophy card').not.toContain(spotName);
      expect(html, 'a spot under review must not show its town on its trophy card').not.toContain(city);
    }
  });

  test('skipper: a stubbed answer arrives in the chat, then the daily cap refuses the next prompt', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'asker' }]);
    const page = await signedInPage(browser, anglers.asker);
    const question = `Which lure for run ${run} in murky water?`;
    const azurePrompts = async () => (await stubCalls('azure')).map((call) => String(call.prompt));

    await navigate(page, testInfo, '/ai/fishing_guide');
    await expect(page.getByText("Ahoy! I'm Skipper")).toBeVisible();
    await typeInto(page, '#prompt-input', question);
    await page.locator('#new-message-form md-filled-button[type="submit"]').click();

    // Question and answer are appended to the open chat with no page load.
    const bubbles = page.locator('#chat_messages .m3-chat-bubble');
    await expect(bubbles.filter({ hasText: question }).first()).toBeVisible();
    await expect(page.locator('.m3-chat-bubble--assistant').last()).toContainText('Stubbed Skipper says');
    await expect(page.locator('.m3-chat-bubble--assistant').last()).toContainText(question);
    await expect(page.locator('#chat-suggestions')).toHaveCount(0);
    // The app called the local stand-in, with this prompt, once.
    expect((await azurePrompts()).filter((prompt) => prompt === question)).toHaveLength(1);

    // The conversation is stored.
    await page.reload();
    await expect(bubbles.filter({ hasText: question }).first()).toBeVisible();
    await expect(page.locator('.m3-chat-bubble--assistant').last()).toContainText('Stubbed Skipper says');

    // At the per-user daily cap the next prompt is refused, and never sent on.
    const usage = await backdoor<{ limit: number; added: number }>('ai_usage_to_cap', { user_id: anglers.asker.id });
    expect(usage.added).toBe(usage.limit - 1);
    const refused = `One too many for run ${run}?`;
    await typeInto(page, '#prompt-input', refused);
    await page.locator('#new-message-form md-filled-button[type="submit"]').click();
    await expect(page.locator('.m3-chat-bubble--assistant').last())
      .toContainText('You have exceeded your AI usage limit for today.');
    expect(await azurePrompts()).not.toContain(refused);
    await page.reload();
    await expect(page.locator('.m3-chat-bubble--assistant').last())
      .toContainText('You have exceeded your AI usage limit for today.');

    // A guest gets the free questions, then the sign-up wall, again without a call.
    const guest = await (await newVisitor(browser)).newPage();
    await guest.goto('/ai/fishing_guide');
    for (let asked = 1; asked <= 3; asked += 1) {
      await typeInto(guest, '#prompt-input', `Guest question ${asked} of run ${run}`);
      await guest.locator('#new-message-form md-filled-button[type="submit"]').click();
      await expect(guest.locator('.m3-chat-bubble--assistant').filter({ hasText: `Guest question ${asked} of run ${run}` })).toBeVisible();
    }
    const walled = `Guest question 4 of run ${run}`;
    await typeInto(guest, '#prompt-input', walled);
    await guest.locator('#new-message-form md-filled-button[type="submit"]').click();
    await expect(guest.getByRole('link', { name: /sign up|create/i }).first()).toBeVisible();
    await expect(guest.locator('.m3-chat-bubble--assistant').filter({ hasText: walled })).toHaveCount(0);
    expect(await azurePrompts()).not.toContain(walled);
  });

  test('account security: sign-in pause, password reset and change notices, throttle, sign out, expired session', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'member' }, { key: 'guessed' }]);
    const member = anglers.member;
    const post = await backdoor<{ id: number }>('post', { user_id: member.id, body: `Own post ${run}` });
    const context = await newVisitor(browser);
    const page = await context.newPage();
    const state = () => backdoor<{ failed_attempts: number; locked: boolean }>('sign_in_state', { user_id: member.id });

    // A second device that is already signed in before the guessing starts.
    const other = await signedInPage(browser, member);

    // Two wrong passwords on top of eight earlier ones reach the limit of ten.
    await backdoor('failed_sign_ins', { user_id: member.id, short_of_lock: 2 });
    await submitSignIn(page, member.email, 'not-the-password-1');
    await expectFlash(page, 'Invalid Email or password.');
    expect(await state()).toMatchObject({ failed_attempts: 9, locked: false });
    await submitSignIn(page, member.email, 'not-the-password-2');
    await expectFlash(page, 'Invalid Email or password.');
    expect(await state()).toMatchObject({ failed_attempts: 10, locked: true });

    // Paused: even the right password is refused, with the same neutral message.
    await submitSignIn(page, member.email, PASSWORD);
    await expectFlash(page, 'Invalid Email or password.');
    await expect(page).not.toHaveURL(/\/feed/);
    // The pause does not sign the angler out anywhere else.
    await other.reload();
    await expect(other).toHaveURL(/\/feed$/);

    // The way back in: a password reset from the emailed link.
    await page.goto('/users/password/new');
    await typeInto(page, '#user_email', member.email);
    await page.locator('md-filled-button[type="submit"]').click();
    await expectFlash(page, /you will receive a password recovery link/i);
    const reset = await waitForMail(member.email, /reset password/i);
    const resetLink = new URL((reset.body.match(/http:\/\/[^"\s]+reset_password_token=[\w-]+/) as RegExpMatchArray)[0]);
    await page.goto(resetLink.pathname + resetLink.search);
    const firstNew = `first-New-${run}!`;
    await typeInto(page, '#user_password', firstNew);
    await typeInto(page, '#user_password_confirmation', firstNew);
    await page.locator('md-filled-button[type="submit"]').click();
    await expect(page).toHaveURL(/\/feed$/);
    expect(await state()).toMatchObject({ failed_attempts: 0, locked: false });
    await waitForMail(member.email, /password was changed/i);

    // Change the password from account settings: a second notice.
    await navigate(page, testInfo, isMobile(testInfo) ? '/users/edit' : '/feed');
    if (!isMobile(testInfo)) await page.goto('/users/edit');
    const secondNew = `second-New-${run}!`;
    await typeInto(page, '#user_password', secondNew);
    await typeInto(page, '#user_password_confirmation', secondNew);
    await typeInto(page, '#user_current_password', firstNew);
    await page.locator('form#edit_user md-filled-button[type="submit"]').click();
    await expectFlash(page, /account has been updated successfully/i);
    await expect.poll(async () => (await mailFor(member.email)).filter((mail) => /password was changed/i.test(mail.subject)).length)
      .toBe(2);

    // Sign out; the new password works. (This is the fifth sign-in for this
    // address, the most Rack::Attack lets through in twenty minutes.)
    await page.goto('/users/edit');
    await page.getByRole('button', { name: /sign out/i }).click();
    await expect(page).toHaveURL(/127\.0\.0\.1:\d+\/$/);
    await page.goto('/feed');
    await expect(page).toHaveURL(/\/users\/sign_in$/);
    await signIn(page, member.email, secondNew);

    // Session gone mid-action (signed out elsewhere, cookies cleared): the next
    // click inside a card lands on the sign-in page, never in a broken frame.
    await page.goto(`/posts/${post.id}`);
    await expect(page.locator('.m3-post-card')).toBeVisible();
    await context.clearCookies();
    await page.locator('.m3-post-card').getByRole('button', { name: /^Like,/ }).click();
    await expect(page).toHaveURL(/\/users\/sign_in$/);
    await expectNoBrokenFrame(page);
    await expect(page.locator('#user_email')).toBeVisible();

    // Repeated guesses at one address are throttled before the tenth: the
    // sixth attempt in twenty minutes is turned away outright.
    const guesser = await (await newVisitor(browser)).newPage();
    await insideOneThrottleWindow(guesser, testInfo, 20 * 60, 45);
    for (let attempt = 1; attempt <= 5; attempt += 1) {
      await submitSignIn(guesser, anglers.guessed.email, `guess-${attempt}`);
      await expectFlash(guesser, 'Invalid Email or password.');
    }
    await submitSignIn(guesser, anglers.guessed.email, 'guess-6');
    await expect(guesser.getByText(/please try again shortly/i)).toBeVisible();
    const guessed = await backdoor<{ failed_attempts: number }>('sign_in_state', { user_id: anglers.guessed.id });
    expect(guessed.failed_attempts).toBe(5);
  });

  // S2F-129: in-app account deletion (App Store guideline 5.1.1(v)), clicked
  // the way an angler does it: Edit Profile -> Account settings -> Delete
  // Account, through Turbo's confirm dialog. A throwaway seeded angler with no
  // content, so the destroy cascade stays small.
  test('account deletion: an angler deletes their account from Account settings, is signed out, and cannot sign back in; a dismissed confirm deletes nothing', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'leaver' }]);
    const leaver = anglers.leaver;
    const page = await signedInPage(browser, leaver);

    await page.goto('/me/edit');
    await page.getByRole('link', { name: /Account settings/ }).click();
    await expect(page).toHaveURL(/\/users\/edit$/);
    const deleteAccount = page.getByRole('button', { name: /Delete Account/ });
    await expect(deleteAccount).toBeVisible();

    // Dismissed: nothing happens, the angler is still here and still signed in.
    let dismissedMessage = '';
    page.once('dialog', async (dialog) => {
      dismissedMessage = dialog.message();
      await dialog.dismiss();
    });
    await deleteAccount.click();
    await expect.poll(() => dismissedMessage).toMatch(/^Permanently delete your account\?/);
    await expect(page).toHaveURL(/\/users\/edit$/);
    await expect(deleteAccount).toBeVisible();
    await page.goto('/feed');
    await expect(page).toHaveURL(/\/feed$/);

    // Accepted: the account is gone and the browser is signed out on the home page.
    await page.goto('/users/edit');
    let acceptedMessage = '';
    page.once('dialog', async (dialog) => {
      acceptedMessage = dialog.message();
      await dialog.accept();
    });
    await deleteAccount.click();
    await expect(page).toHaveURL(new URL('/', page.url()).href);
    expect(acceptedMessage).toMatch(/^Permanently delete your account\?/);
    await expectFlash(page, 'Bye! Your account has been successfully cancelled.');
    await page.goto('/feed');
    await expect(page).toHaveURL(/\/users\/sign_in$/);

    // The deleted account's email and password no longer sign in: a failed
    // sign-in comes back to the landing page's login tab (LandingFailureApp).
    await submitSignIn(page, leaver.email, PASSWORD);
    await expectFlash(page, 'Invalid Email or password.');
    await expect(page).toHaveURL(/\/\?auth=login$/);
    await expect(page.locator('#login_user_email')).toBeVisible();
  });

  // S2F-130: deleting a catch the way an angler does it, from the Edit form
  // that opens inside its logbook card (a Turbo frame), answered by a turbo
  // stream. A public catch with a photo, a length and a weight, so it holds
  // both of its species' records in the Trophy Case (the awarder needs a
  // photo); the photo is ordinary, so moderation has nothing to wait for.
  test('logbook: delete a catch, it leaves the logbook, the crew\'s feed and the Trophy Case', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }, { key: 'crew', follows: ['angler'] }], { fish: true });
    const species = (fish as { name: string }).name;
    const angler = await signedInPage(browser, anglers.angler);
    const crew = await signedInPage(browser, anglers.crew);

    // Logged and shared: the follower sees it in the crew's catches and as both records.
    const notes = `Doomed catch ${run}`;
    const photo = pngFixture(`doomed ${run}`, [40, 160, 90], { width: 48, height: 40 });
    const catchPath = await logCatchThroughForm(angler, testInfo, { species, photo, weight: '4.2', length: '18', notes, share: true });
    const catchId = catchPath.replace('/catches/', '');
    await crew.goto('/feed?type=catches');
    await expect(crew.locator('.m3-spot-card').filter({ hasText: species }).first()).toBeVisible();
    await crew.goto('/trophies');
    await expect(crew.locator('.m3-trophy-card').filter({ hasText: species })).toHaveCount(2);

    // Logbook -> the card's Edit (opens in the card's frame) -> Delete catch.
    await angler.goto('/catches');
    const card = angler.locator(`turbo-frame#catch_${catchId}`);
    await expect(card).toContainText(notes);
    await card.locator(`#edit_catch_${catchId}`).click();
    const deleteCatch = card.getByRole('link', { name: /Delete catch/ });
    await expect(deleteCatch).toBeVisible();
    await expect(angler).toHaveURL(/\/catches$/);
    await angler.evaluate(() => { (window as unknown as { sameDocument?: boolean }).sameDocument = true; });
    // The confirm (S2F-210, delete_confirm) is accepted here; "delete catch asks first" asserts it.
    angler.once('dialog', (dialog) => dialog.accept());
    await deleteCatch.click();

    // The card leaves the page, the flash says so, and the page was not reloaded.
    await expectFlash(angler, 'Catch was successfully deleted.');
    await expect(angler.locator(`turbo-frame#catch_${catchId}`)).toHaveCount(0);
    await expect(angler.getByText(notes)).toHaveCount(0);
    await expectNoBrokenFrame(angler);
    expect(await angler.evaluate(() => (window as unknown as { sameDocument?: boolean }).sameDocument),
      'the delete was answered in place, not by a full reload').toBe(true);
    await expect(angler).toHaveURL(/\/catches$/);

    // Still gone after a reload.
    await angler.reload();
    await expect(angler).toHaveURL(/\/catches$/);
    await expect(angler.getByRole('link', { name: /log a catch|log your first catch/i }).first()).toBeVisible();
    await expect(angler.locator(`turbo-frame#catch_${catchId}`)).toHaveCount(0);
    expect(await angler.content()).not.toContain(notes);

    // Gone for the crew: not in their catches, not in the Trophy Case. Each
    // page first proves it rendered (the Catches filter active over the feed's
    // list, the Trophy Case heading), so an error page cannot pass the absence.
    await crew.goto('/feed?type=catches');
    await expect(crew.getByRole('tablist', { name: 'Filter feed by type' }).getByRole('tab', { selected: true })).toHaveText(/Catches/);
    await expect(crew.locator('#feed_items')).toBeAttached();
    await expect(crew.locator('.m3-spot-card').filter({ hasText: species })).toHaveCount(0);
    expect(await crew.content(), '/feed?type=catches must not show a deleted catch').not.toContain(species);
    await crew.goto('/trophies');
    await expect(crew.getByRole('heading', { level: 1, name: /Trophy Case/ })).toBeVisible();
    await expect(crew.locator('.m3-trophy-card').filter({ hasText: species })).toHaveCount(0);
    expect(await crew.content(), '/trophies must not show a deleted catch').not.toContain(species);

    // Its old URL answers both like an id that never existed.
    for (const page of [crew, angler]) {
      await page.goto(catchPath);
      await expect(page).toHaveURL(/\/spots$/);
      await expectFlash(page, 'Record not found');
    }
  });

  // S2F-210 (delete_confirm, I-096): Delete catch, Delete (spot) and Delete
  // trip ask "are you sure?" first. Dismissed, nothing is deleted and the page
  // stays; accepted, the record is deleted as before. The e2e app runs with
  // every flag on (test environment), so these walk the flag-on path.
  test('delete catch asks first', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const { id: fishId, name: species } = fish as { id: number; name: string };
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: `Confirm Catch Pond ${run}`,
      lat: 28.5, long: -81.4, visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const bait = `Confirm bait ${run}`;
    const { id } = await backdoor<{ id: number }>('recent_catch', { user_id: anglers.angler.id, spot_id: spot.id,
      fish_id: fishId, bait, minutes_ago: 30 });
    const catchPath = `/catches/${id}`;
    const angler = await signedInPage(browser, anglers.angler);

    await angler.goto(`${catchPath}/edit`);
    const deleteCatch = angler.getByRole('link', { name: /Delete catch/ });
    await expect(deleteCatch).toBeVisible();

    // Dismissed: the edit page stays and the catch is still in the logbook.
    expect(await answerDeleteConfirm(angler, deleteCatch, 'dismiss')).toBe("Delete this catch? This can't be undone.");
    await expect(angler).toHaveURL(new RegExp(`${catchPath}/edit$`));
    await expect(deleteCatch).toBeVisible();
    await angler.goto('/catches');
    await expect(angler.locator(`turbo-frame#catch_${id}`)).toBeVisible();
    await angler.goto(catchPath);
    await expect(angler).toHaveURL(new RegExp(`${catchPath}$`));
    await expect(angler.getByText(species).first()).toBeVisible();

    // Accepted: deleted as before; its URL answers like an id that never existed.
    await angler.goto(`${catchPath}/edit`);
    expect(await answerDeleteConfirm(angler, deleteCatch, 'accept')).toBe("Delete this catch? This can't be undone.");
    await expectFlash(angler, 'Catch was successfully deleted.');
    await angler.goto('/catches');
    await expect(angler.getByRole('link', { name: /log a catch|log your first catch/i }).first()).toBeVisible();
    await expect(angler.locator(`turbo-frame#catch_${id}`)).toHaveCount(0);
    await angler.goto(catchPath);
    await expect(angler).toHaveURL(/\/spots$/);
    await expectFlash(angler, 'Record not found');
  });

  test('delete spot asks first', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }]);
    const name = `Confirm Spot ${run}`;
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.owner.id, name, lat: 28.5,
      long: -81.4, visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const owner = await signedInPage(browser, anglers.owner);
    const editPath = `/spots/${spot.id}/edit`;

    await owner.goto(editPath);
    const deleteSpot = owner.getByRole('link', { name: /delete .* fishing spot/i });
    await expect(deleteSpot).toBeVisible();

    // Dismissed: the edit page stays and the spot is still listed.
    expect(await answerDeleteConfirm(owner, deleteSpot, 'dismiss')).toBe("Delete this spot? This can't be undone.");
    await expect(owner).toHaveURL(new RegExp(`${editPath}$`));
    await expect(deleteSpot).toBeVisible();
    await owner.goto('/spots');
    await expect(owner.locator('.m3-spot-card').filter({ hasText: name })).toHaveCount(1);

    // Accepted: deleted as before.
    await owner.goto(editPath);
    expect(await answerDeleteConfirm(owner, deleteSpot, 'accept')).toBe("Delete this spot? This can't be undone.");
    await expectFlash(owner, 'Spot was successfully destroyed.');
    await owner.goto('/spots');
    await expect(owner.locator('.m3-spot-card').filter({ hasText: name })).toHaveCount(0);
    await owner.goto(`/spots/${spot.id}`);
    await expectFlash(owner, 'Record not found');
  });

  test('delete trip asks first', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'creator' }]);
    const tripName = `Confirm Trip ${run}`;
    const { id } = await backdoor<{ id: number }>('trip', { name: tripName, creator_id: anglers.creator.id, spots: [],
      start_in_days: 7, end_in_days: 8 });
    const tripPath = `/trips/${id}`;
    const creator = await signedInPage(browser, anglers.creator);

    await creator.goto(tripPath);
    const deleteTrip = creator.getByRole('link', { name: /delete .* trip/i });
    await expect(deleteTrip).toBeVisible();

    // Dismissed: the trip page stays and the trip is still listed.
    expect(await answerDeleteConfirm(creator, deleteTrip, 'dismiss')).toBe("Delete this trip? This can't be undone.");
    await expect(creator).toHaveURL(new RegExp(`${tripPath}$`));
    await expect(deleteTrip).toBeVisible();
    await creator.goto('/trips');
    await expect(creator.locator('turbo-frame[id^="trip_"]').filter({ hasText: tripName })).toBeVisible();

    // Accepted: deleted as before.
    await creator.goto(tripPath);
    expect(await answerDeleteConfirm(creator, deleteTrip, 'accept')).toBe("Delete this trip? This can't be undone.");
    await expectFlash(creator, 'Trip was successfully destroyed.');
    await creator.goto('/trips');
    await expect(creator.getByText(tripName)).toHaveCount(0);
    await creator.goto(tripPath);
    await expectFlash(creator, 'Record not found');
  });

  test('admin: dashboard, analytics, reports queue; everyone else is refused', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'admin', admin: true }, { key: 'author' }, { key: 'reporter' }]);
    const allowedBody = `Fine post ${run}`;
    const removedBody = `Bad post ${run}`;
    const allowed = await backdoor<{ id: number }>('post', { user_id: anglers.author.id, body: allowedBody });
    const removed = await backdoor<{ id: number }>('post', { user_id: anglers.author.id, body: removedBody });
    for (const target of [allowed, removed]) {
      await backdoor('report', { user_id: anglers.reporter.id, post_id: target.id, reason: `Reason ${run}` });
    }
    const adminPaths = ['/admin', '/admin/ai_usage', '/admin/engagement', '/admin/funnel', '/admin/growth', '/admin/top_users',
      '/admin/new_users', '/admin/last_logged_in', '/admin/messages', '/admin/email_prospects', '/admin/reports'];

    const admin = await signedInPage(browser, anglers.admin);
    const scriptErrors: string[] = [];
    admin.on('pageerror', (error) => scriptErrors.push(error.message));

    // Reported content is hidden from the reporter while it waits.
    const reporter = await signedInPage(browser, anglers.reporter);
    await reporter.goto(`/posts/${allowed.id}`);
    await expectFlash(reporter, 'That post is under review.');

    await navigate(admin, testInfo, '/admin');
    await expect(admin.locator('.admin__sidebar')).toBeVisible();
    await expect(admin.locator('canvas').first()).toBeVisible();
    // S2F-040: the bite mode panel (counts only) shows whatever the flag stage.
    const biteMode = admin.locator('#bite-mode');
    await expect(biteMode.getByRole('heading', { name: 'Bite mode', exact: true })).toBeVisible();
    await expect(biteMode).toContainText('Catches per angler who logged');
    // S2F-204: the catches sent late panel (counts only) shows whatever the offline_catch_queue flag stage.
    const lateCatches = admin.locator('#late-catches');
    await expect(lateCatches.getByRole('heading', { name: 'Catches sent late', exact: true })).toBeVisible();
    await expect(lateCatches).toContainText('Anglers who sent one');
    await expect(lateCatches.getByRole('heading', { name: 'By week', exact: true })).toBeVisible();
    // S2F-230: the catch times panel (counts only) shows whatever the catch_local_time flag stage.
    const catchTimes = admin.locator('#catch-times');
    await expect(catchTimes.getByRole('heading', { name: 'Catch times', exact: true })).toBeVisible();
    for (const group of ['Bite mode catches', 'Catches sent late']) await expect(catchTimes).toContainText(group);
    await expect(catchTimes).toContainText('Share with a time zone');
    // S2F-062: the what works here panel (counts only) shows whatever the flag stage.
    const spotPatterns = admin.locator('#spot-patterns');
    await expect(spotPatterns.getByRole('heading', { name: 'What works here', exact: true })).toBeVisible();
    await expect(spotPatterns).toContainText('Shown anglers who logged');
    // S2F-085: the want to try panel (counts only) shows whatever the want_to_try_spots flag stage.
    const wantToTry = admin.locator('#want-to-try');
    await expect(wantToTry.getByRole('heading', { name: 'Want to try', exact: true })).toBeVisible();
    await expect(wantToTry).toContainText('Marked share of 7-day saves');
    // S2F-082: the trip forecast panel (counts only) shows whatever the flag stage.
    const tripForecast = admin.locator('#trip-forecast');
    await expect(tripForecast.getByRole('heading', { name: 'Trip forecast', exact: true })).toBeVisible();
    await expect(tripForecast).toContainText('Shown anglers who were active');
    // S2F-221: the light and moon panel (counts only) shows whatever the spot_light_times flag stage.
    const lightTimes = admin.locator('#light-times');
    await expect(lightTimes.getByRole('heading', { name: 'Light and moon', exact: true })).toBeVisible();
    await expect(lightTimes).toContainText('Shown anglers who logged');
    // S2F-101: the smart catch form panel (counts only) shows whatever the flag stage.
    const smartForm = admin.locator('#smart-catch-form');
    await expect(smartForm.getByRole('heading', { name: 'Smart catch form', exact: true })).toBeVisible();
    await expect(smartForm).toContainText('Prefill kept');
    // S2F-153: the personal bests panel (counts only) shows whatever the personal_bests flag stage.
    const personalBests = admin.locator('#personal-bests');
    await expect(personalBests.getByRole('heading', { name: 'Personal bests', exact: true })).toBeVisible();
    await expect(personalBests).toContainText('Share with a size');
    await expect(personalBests.getByRole('heading', { name: 'By week', exact: true })).toBeVisible();
    // S2F-241: the season review panel (counts only) shows whatever the season_review flag stage.
    const seasonReview = admin.locator('#season-review');
    await expect(seasonReview.getByRole('heading', { name: 'Season review', exact: true })).toBeVisible();
    await expect(seasonReview).toContainText('Openers who logged');
    // S2F-251: the my baits panel (counts only) shows whatever the my_baits flag stage.
    const myBaits = admin.locator('#my-baits');
    await expect(myBaits.getByRole('heading', { name: 'My baits', exact: true })).toBeVisible();
    await expect(myBaits).toContainText('Openers who logged');
    // S2F-092: the bite reports panel (counts only) shows whatever the spot_bite_reports flag stage.
    const biteReports = admin.locator('#bite-reports');
    await expect(biteReports.getByRole('heading', { name: 'Bite reports', exact: true })).toBeVisible();
    await expect(biteReports).toContainText('Anglers who posted one');
    await expect(biteReports.getByRole('heading', { name: 'Bite reports per week', exact: true })).toBeVisible();
    // S2F-164: the shared catch signups panel (counts only) shows whatever the catch_share_link flag stage.
    const shareSignups = admin.locator('#catch-share-signups');
    await expect(shareSignups.getByRole('heading', { name: 'Shared catch signups', exact: true })).toBeVisible();
    await expect(shareSignups).toContainText('From shared links (total)');
    // S2F-153: a wide panel table scrolls inside its card; the page itself
    // never scrolls sideways on a phone. Compared with the configured
    // viewport, not window.innerWidth: a mobile browser widens its layout
    // viewport to fit content that overflows. Polled: Chart.js redraws its
    // canvases a moment after a resize, and an old canvas can stick out
    // briefly. A miss names the parts of the page whose removal makes it fit
    // (each is hidden and restored in the same task, so a retry sees the
    // same page).
    const pageFits = (width: number) => admin.evaluate((limit) => {
      const scrollWidth = document.documentElement.scrollWidth;
      if (scrollWidth <= limit) return 'fits';
      const name = (el: Element) => `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ''}${[...el.classList].map((c) => `.${c}`).join('')}`;
      const culprits = [...document.querySelectorAll('.admin__main > *, .admin > *, body > *')].filter((el) => {
        const html = el as HTMLElement;
        const before = html.style.display;
        html.style.display = 'none';
        const fits = document.documentElement.scrollWidth <= limit;
        html.style.display = before;
        return fits;
      }).map(name);
      return `${scrollWidth}px wide; fits without: ${culprits.join(', ') || 'no single part'}`;
    }, width);
    // Phones only: the panel overflow was a phone bug (the stacked layout
    // under 900px). On the CI desktop runner the shared top app bar, not an
    // admin panel, makes the page 4px too wide; that is outside this check.
    const configured = admin.viewportSize() ?? { width: 1280, height: 720 };
    const widths = configured.width < 900 ? [360, 390, configured.width] : [];
    for (const width of widths) {
      await admin.setViewportSize({ width, height: configured.height });
      await expect.poll(() => pageFits(width), { message: `/admin scroll width at a ${width}px viewport` }).toBe('fits');
    }
    for (const path of adminPaths) {
      const response = await admin.goto(path);
      expect(response?.status(), `${path} for an admin`).toBe(200);
      await expect(admin.locator('.admin__main h1, .admin__main h2').first()).toBeVisible();
    }
    expect(scriptErrors).toEqual([]);

    // The queue: allow one post, delete the other.
    const queued = (body: string) => admin.locator('.card').filter({ hasText: body });
    await expect(queued(allowedBody)).toContainText(`Reason ${run}`);
    await expect(queued(allowedBody)).toContainText(anglers.author.name);
    await queued(allowedBody).getByRole('button', { name: 'Allow' }).click();
    await expectFlash(admin, 'Content approved and restored to feeds.');
    await expect(queued(allowedBody)).toHaveCount(0);
    admin.once('dialog', (dialog) => dialog.accept());
    await queued(removedBody).getByRole('button', { name: 'Delete' }).click();
    await expectFlash(admin, 'Content deleted.');
    await admin.reload();
    await expect(queued(allowedBody)).toHaveCount(0);
    await expect(queued(removedBody)).toHaveCount(0);

    // For everyone else: the allowed post is back, the deleted one is gone.
    await reporter.goto(`/posts/${allowed.id}`);
    await expect(reporter.locator('.m3-post-card').filter({ hasText: allowedBody })).toBeVisible();
    await reporter.goto(`/posts/${removed.id}`);
    await expectFlash(reporter, 'Record not found');

    // A signed-in angler who is not an admin is refused on every admin URL...
    for (const path of adminPaths) {
      await reporter.goto(path);
      await expect(reporter, `${path} for a non-admin`).toHaveURL(/\/(feed)?$/);
      await expectFlash(reporter, 'Admin: Access Denied');
      await expect(reporter.locator('.admin__sidebar')).toHaveCount(0);
    }
    // ...including the queue's actions, sent by hand with a valid session.
    await backdoor('report', { user_id: anglers.admin.id, post_id: allowed.id, reason: `Second look ${run}` });
    const forged = await reporter.evaluate(async (postId) => {
      const token = (document.querySelector('meta[name="csrf-token"]') as HTMLMetaElement).content;
      const response = await fetch('/admin/reports/remove', { method: 'POST', redirect: 'manual',
        headers: { 'X-CSRF-Token': token, 'Content-Type': 'application/x-www-form-urlencoded' },
        body: `reportable_type=Post&reportable_id=${postId}` });
      return response.type;
    }, allowed.id);
    expect(forged).toBe('opaqueredirect');
    await admin.goto('/admin/reports');
    await expect(queued(allowedBody)).toContainText(`Second look ${run}`);

    // ...and a signed-out visitor is sent to sign in.
    const visitor = await (await newVisitor(browser)).newPage();
    for (const path of ['/admin', '/admin/reports', '/admin/ai_usage']) {
      await visitor.goto(path);
      await expect(visitor, `${path} signed out`).toHaveURL(/\/users\/sign_in$/);
    }
  });

  test('public pages, signed out: landing, spot directory and hubs, species, FAQ, sitemap, cache headers', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'owner' }], { fish: true });
    const city = `Port ${run}`;
    const secretCity = `Secret ${run}`;
    const publicName = `Public Pier ${run}`;
    const privateName = `Hidden Hole ${run}`;
    const tail = [...run.slice(-3)].map((digit) => (Number(digit) % 4) + 1).join('');
    const exact = { lat: `29.563${tail}`, long: `-81.214${tail}` };
    const listed = await backdoor<{ id: number; slug: string }>('spot', { user_id: anglers.owner.id, name: publicName,
      lat: exact.lat, long: exact.long, visibility: 'public_spot', city, state: 'Georgia', text: `Fish the pilings ${run}` });
    const hidden = await backdoor<{ id: number; slug: string | null }>('spot', { user_id: anglers.owner.id, name: privateName,
      lat: '30.111111', long: '-80.222222', visibility: 'private_spot', city: secretCity, state: 'Georgia' });
    // A spot that was public, and so has a public URL, until its owner took it back.
    const withdrawnName = `Old Jetty ${run}`;
    const withdrawn = await backdoor<{ id: number; slug: string }>('spot', { user_id: anglers.owner.id, name: withdrawnName,
      lat: '30.333333', long: '-80.444444', visibility: 'public_spot', city: secretCity, state: 'Georgia' });
    const visitor = await (await newVisitor(browser)).newPage();
    const citySlug = city.toLowerCase().replace(/ /g, '-');
    const listingCache = 'max-age=300, public, must-revalidate';

    // Landing page.
    await visitor.goto('/');
    await expect(visitor.getByRole('heading', { level: 1 })).toContainText('Your A.I. fishing guide.');
    await expect(visitor.locator('form[action="/users"]')).toBeVisible();
    await expect(visitor.getByRole('link', { name: /ask skipper free/i })).toBeVisible();

    // Directory -> state hub -> city hub -> spot page, by the links a visitor follows.
    let response = await visitor.goto('/fishing-spots');
    expect(response?.headers()['cache-control']).toBe(listingCache);
    expect(response?.headers().etag).toBeTruthy();
    await expect(visitor.getByRole('link', { name: publicName })).toBeVisible();
    await visitor.getByRole('link', { name: 'Georgia Fishing Spots' }).click();
    await expect(visitor).toHaveURL(/\/fishing-spots\/state\/georgia$/);
    await expect(visitor.getByRole('link', { name: publicName })).toBeVisible();
    response = await visitor.goto(`/fishing-spots/city/georgia/${citySlug}`);
    expect(response?.status()).toBe(200);
    expect(response?.headers()['cache-control']).toBe(listingCache);
    await visitor.getByRole('link', { name: publicName }).click();
    await expect(visitor).toHaveURL(new RegExp(`/fishing-spots/${listed.slug}$`));
    await expect(visitor.getByRole('heading', { level: 1 })).toHaveText(`${publicName} Fishing`);
    await expect(visitor.locator('.m3-public-spot__location')).toContainText(`${city}, Georgia`);
    await expect(visitor.locator('.m3-public-spot__coords')).toContainText('Approximate area: 29.56, -81.21');
    await expect(visitor.locator('.m3-public-spot__map')).toHaveAttribute('data-map-lat-value', '29.56');
    await expect(visitor.locator('.m3-public-spot__map')).toHaveAttribute('data-map-lng-value', '-81.21');
    await expect(visitor.locator('.m3-public-spot__map')).toHaveClass(/leaflet-container/);
    await expect(visitor.locator('link[rel="canonical"]')).toHaveAttribute('href', new RegExp(`/fishing-spots/${listed.slug}$`));
    for (const leak of [exact.lat.slice(0, 7), exact.long.slice(0, 8)]) expect(await visitor.content()).not.toContain(leak);

    // Cache headers as designed: shared, five minutes, revalidated by ETag.
    const spotPage = await visitor.request.get(`/fishing-spots/${listed.slug}`);
    expect(spotPage.headers()['cache-control']).toBe(listingCache);
    const revalidated = await visitor.request.get(`/fishing-spots/${listed.slug}`,
      { headers: { 'If-None-Match': spotPage.headers().etag } });
    expect(revalidated.status()).toBe(304);

    // The private spots are nowhere: no page, no hub, no listing, no map marker, no sitemap
    // entry. That holds for the one whose page was public a moment ago, too.
    expect(hidden.slug).toBeFalsy();
    expect(withdrawn.slug).toBeTruthy();
    expect((await visitor.request.get(`/fishing-spots/${withdrawn.slug}`)).status()).toBe(200);
    await backdoor('spot_visibility', { id: withdrawn.id, visibility: 'private_spot' });
    expect((await visitor.request.get(`/fishing-spots/${withdrawn.slug}`)).status()).toBe(404);
    const privateSlug = privateName.toLowerCase().replace(/ /g, '-');
    for (const path of [`/fishing-spots/${privateSlug}`, `/fishing-spots/${privateSlug}-georgia`,
      `/fishing-spots/city/georgia/${secretCity.toLowerCase().replace(/ /g, '-')}`]) {
      expect((await visitor.request.get(path)).status(), path).toBe(404);
    }
    const sitemap = await (await visitor.request.get('/sitemap.xml')).text();
    expect(sitemap).toContain(`/fishing-spots/${listed.slug}`);
    expect(sitemap).toContain(`/fishing-spots/city/georgia/${citySlug}`);
    const mapData = await (await visitor.request.get('/fishing-spots/map_data')).text();
    expect(mapData).toContain(publicName);
    for (const [where, body] of [['directory', await (await visitor.request.get('/fishing-spots')).text()],
      ['state hub', await (await visitor.request.get('/fishing-spots/state/georgia')).text()],
      ['sitemap', sitemap], ['map data', mapData]] as const) {
      expect(body, `${where} must not list a private spot`).not.toContain(privateName);
      expect(body, `${where} must not list a spot taken private`).not.toContain(withdrawnName);
      expect(body, `${where} must not name a private spot's city`).not.toContain(secretCity);
      expect(body, `${where} must not carry exact coordinates`).not.toContain(exact.lat.slice(0, 7));
    }
    await visitor.goto(`/spots/${hidden.id}`);
    await expect(visitor).toHaveURL(/\/users\/sign_in$/);
    await visitor.goto('/fishing-spots/map');
    await expect(visitor.locator('.leaflet-container')).toBeVisible();

    // Species pages, FAQ and the other keyword pages.
    response = await visitor.goto('/fish');
    expect(response?.headers()['cache-control']).toBe('max-age=21600, public');
    await visitor.getByRole('link', { name: (fish as { name: string }).name }).first().click();
    await expect(visitor).toHaveURL(/\/fish\/runfish-\d+$/);
    await expect(visitor.getByRole('heading', { level: 1 })).toContainText((fish as { name: string }).name);
    response = await visitor.goto('/faq');
    expect(response?.headers()['cache-control']).toBe('max-age=21600, public');
    await expect(visitor.getByRole('heading', { level: 1 })).toBeVisible();
    response = await visitor.goto('/best-times-to-fish');
    expect(response?.headers()['cache-control']).toBe('max-age=10800, public');
    await expect(visitor.getByRole('heading', { level: 1 })).toBeVisible();
    for (const path of ['/fishing-spot-finder', '/terms-and-conditions', '/privacy-policy']) {
      response = await visitor.goto(path);
      expect(response?.status(), path).toBe(200);
      await expect(visitor.getByRole('heading').first()).toBeVisible();
    }
    expect((await visitor.request.get('/up')).status()).toBe(200);
    expect((await visitor.request.get('/fishing-spots/no-such-spot')).status()).toBe(404);

    // Signed in, the same listing must not be stored by shared caches.
    const member = await signedInPage(browser, anglers.owner);
    const personal = await member.request.get('/fishing-spots');
    expect(personal.headers()['cache-control']).toBe('max-age=300, private, must-revalidate');
  });

  test('bite mode: log three fish in three taps, undo one, the logbook keeps them private', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }, { key: 'crew', follows: ['angler'] }], { fish: true });
    const species = (fish as { name: string }).name;
    const spotName = `Bite Cove ${run}`;
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: spotName, lat: 28.4, long: -81.3,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const angler = await signedInPage(browser, anglers.angler);
    const crew = await signedInPage(browser, anglers.crew);

    // The owner's spot page offers bite mode; it opens on /catches/bite for that spot.
    await angler.goto(`/spots/${spot.id}`);
    await angler.getByRole('link', { name: /bite mode/i }).click();
    await expect(angler).toHaveURL(new RegExp(`/catches/bite\\?spot_id=${spot.id}`));
    await expect(angler.getByRole('heading', { level: 1 })).toContainText(spotName);
    const tally = angler.locator('#bite_tally');
    await expect(tally).toContainText('No fish yet this session');
    await expect(angler.getByRole('button', { name: /undo last/i })).toBeDisabled();

    // S2F-041: the page says which bait the next catch gets (none yet: no
    // recent bait at this spot), and the angler can change it for the session.
    const bait = angler.locator('#bite_bait');
    await expect(bait).toHaveText('Bait: none');
    await angler.locator('.m3-bite-mode__bait-change summary').click();
    await angler.getByLabel('Bait / lure').fill('Spinnerbait');
    await angler.getByRole('button', { name: 'Use this bait' }).click();
    await expect(bait).toHaveText('Bait: Spinnerbait');
    const baitUrl = new URL(angler.url());
    expect(baitUrl.searchParams.get('bait')).toBe('Spinnerbait');
    // The reload keeps this session (its start travels as `since`).
    expect(baitUrl.searchParams.get('since')).toMatch(/^\d+$/);
    await expect(tally).toContainText('No fish yet this session');

    // One tap per fish; the page stays put and only the tally changes.
    const bass = angler.locator('.m3-bite-mode__species').getByRole('button', { name: 'Largemouth Bass' });
    await bass.click();
    await expect(tally).toContainText('1 Largemouth Bass this session');
    // S2F-042: the confirmation is one line in the tally card, not a snackbar.
    await expect(tally.locator('.m3-bite-mode__last-action')).toHaveText('Logged Largemouth Bass.');
    const tappedAt = Date.now();

    // Any catalog species through "Other".
    await angler.locator('.m3-bite-mode__other summary').click();
    await angler.locator('.m3-bite-mode__other select[name="fish_id"]').selectOption({ label: species });
    await angler.locator('.m3-bite-mode__other').getByRole('button', { name: 'Log' }).click();
    await expect(tally).toContainText(`1 Largemouth Bass, 1 ${species} this session`);

    // A second Largemouth Bass. A repeat of the same species inside three
    // seconds is taken for a double tap, so the angler's next fish comes later.
    // sleep-ok: the three-second double-tap window is the behaviour under test
    await angler.waitForTimeout(Math.max(0, 3_200 - (Date.now() - tappedAt)));
    await bass.click();
    await expect(tally).toContainText(`2 Largemouth Bass, 1 ${species} this session`);
    await expect(angler).toHaveURL(/\/catches\/bite/);

    // Undo takes back the newest one only.
    await angler.getByRole('button', { name: /undo last/i }).click();
    await expect(tally).toContainText(`1 Largemouth Bass, 1 ${species} this session`);
    await expect(tally.locator('.m3-bite-mode__last-action')).toHaveText('Removed the last catch.');

    // The logbook keeps both, private.
    await angler.getByRole('link', { name: /done/i }).click();
    await expect(angler).toHaveURL(/\/catches$/);
    const logged = angler.locator('turbo-frame[id^="catch_"]').filter({ hasText: species });
    await expect(logged).toHaveCount(1);
    await expect(angler.locator('turbo-frame[id^="catch_"]').filter({ hasText: 'Largemouth Bass' })).toHaveCount(1);
    // Both the tapped fish and the "Other" one got the chosen bait.
    await expect(logged).toContainText('Spinnerbait');
    await expect(angler.locator('turbo-frame[id^="catch_"]').filter({ hasText: 'Largemouth Bass' })).toContainText('Spinnerbait');
    const catchPath = `/catches/${((await logged.getAttribute('id')) as string).replace('catch_', '')}`;

    // Nobody else sees them: not in a follower's feed, not by URL.
    for (const path of ['/feed', '/feed?type=catches', `/profiles/${anglers.angler.id}?type=catches`]) {
      await crew.goto(path);
      expect(await crew.content(), `${path} must not show a bite-mode catch`).not.toContain(species);
    }
    await crew.goto(catchPath);
    await expect(crew).toHaveURL(/\/spots$/);
    await expectFlash(crew, 'Record not found');
  });

  // S2F-090: the "How was it?" card on a spot page (flag spot_bite_reports,
  // on in the test environment the e2e job boots). A report is one per spot
  // per 6 hours, so the second one goes on a second public spot.
  test('bite reports: post a skunked day and an ice report on a public spot, see them in your own list, delete one', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }, { key: 'reporter' }]);
    const lake = await backdoor<{ id: number }>('spot', { user_id: anglers.owner.id, name: `Skunk Lake ${run}`, lat: 46.1, long: -94.2,
      visibility: 'public_spot', city: 'Stubhaven', state: 'Minnesota' });
    const bay = await backdoor<{ id: number }>('spot', { user_id: anglers.owner.id, name: `Ice Bay ${run}`, lat: 46.3, long: -94.4,
      visibility: 'public_spot', city: 'Stubhaven', state: 'Minnesota' });
    const reporter = await signedInPage(browser, anglers.reporter);

    // The card: four choices, the optional fields, and who will see the report.
    await reporter.goto(`/spots/${lake.id}`);
    const card = reporter.locator('#bite_reports');
    await expect(card.getByText('How was it?')).toBeVisible();
    for (const label of ['Skunked (no bites)', 'Slow', 'Good', 'Hot']) {
      await expect(card.locator('.m3-bite-choice__label', { hasText: label })).toBeVisible();
    }
    await expect(card.getByText("Seen for 7 days by this spot's owners and anglers who follow you.")).toBeVisible();
    await expect(reporter.locator('#own_bite_reports')).toHaveCount(0);

    // A skunked day is a real result.
    await card.locator('label.m3-bite-choice', { hasText: 'Skunked (no bites)' }).click();
    await expect(card.getByRole('radio', { name: 'Skunked (no bites)' })).toBeChecked();
    const note = `Nothing on jigs ${run}`;
    await typeInto(reporter, '#bite_reports md-outlined-text-field[name="spot_report[note]"]', note);
    await submitForm(reporter, card.locator('[type="submit"]', { hasText: 'Post report' }));
    await expectFlash(reporter, 'Bite report posted.');
    // Turbo follows the redirect by fetch, which drops the #bite_reports fragment.
    await expect(reporter).toHaveURL(new RegExp(`/spots/${lake.id}(#bite_reports)?$`));
    const own = reporter.locator('#own_bite_reports');
    await expect(own.getByText('Your bite reports here')).toBeVisible();
    const first = own.locator('.m3-bite-report').first();
    await expect(first).toContainText('Skunked (no bites)');
    await expect(first).toContainText('Today');
    await expect(first).toContainText(note);
    await expect(first).not.toContainText('Ice:');

    // An ice report on the second spot: the ice line always carries the
    // state-agency line, and never calls the ice safe.
    await reporter.goto(`/spots/${bay.id}`);
    await card.locator('label.m3-bite-choice', { hasText: 'Slow' }).click();
    await typeInto(reporter, '#bite_reports md-outlined-text-field[name="spot_report[ice_thickness_in]"]', '6.5');
    await submitForm(reporter, card.locator('[type="submit"]', { hasText: 'Post report' }));
    await expectFlash(reporter, 'Bite report posted.');
    const iceReport = own.locator('.m3-bite-report').first();
    await expect(iceReport).toContainText('Slow');
    await expect(iceReport).toContainText(/Ice: 6\.5 in \(angler-reported, [A-Z][a-z]{2} \d{1,2}\)/);
    await expect(iceReport).toContainText('Not a safety guarantee. Check ice conditions with your state agency before going out.');
    expect(await iceReport.innerText()).not.toMatch(/\b(safe|verified|confirmed)\b/i);
    // S2F-112 (I-057): scrolled to the very bottom, the whole disclaimer sits
    // above the fixed Mark Spot button, on a phone (above the bottom nav) and
    // on desktop alike.
    await reporter.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
    await expect.poll(() => reporter.evaluate(() =>
      Math.ceil(window.scrollY + window.innerHeight) >= document.documentElement.scrollHeight - 1)).toBe(true);
    const disclaimerBox = await iceReport.locator('.m3-bite-report__ice-disclaimer').boundingBox();
    const fabBox = await reporter.locator('.m3-fab--mark-spot').boundingBox();
    if (disclaimerBox === null) throw new Error('the ice disclaimer is not on the page');
    if (fabBox === null) throw new Error('the Mark Spot button is not on the spot page');
    expect(disclaimerBox.y + disclaimerBox.height, 'the ice disclaimer ends above the Mark Spot button')
      .toBeLessThanOrEqual(fabBox.y);

    // Delete the first one, after the confirm; its list goes with it.
    await reporter.goto(`/spots/${lake.id}`);
    reporter.once('dialog', (dialog) => dialog.accept());
    await own.locator('.m3-bite-report').first().getByRole('button', { name: 'Delete' }).click();
    await expectFlash(reporter, 'Bite report deleted.');
    await expect(reporter.locator('#own_bite_reports')).toHaveCount(0);
    await expect(reporter.getByText(note)).toHaveCount(0);
    await expect(card).toBeVisible();
  });

  // S2F-090 QA: the refusals a member meets in the browser. No bite chosen
  // re-renders with the chips' error; a second report within 6 hours is
  // refused with the model's message; dismissing the delete confirm keeps it.
  test('bite reports: no bite chosen and a repeat are refused on the page, and a dismissed confirm deletes nothing', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }, { key: 'reporter' }]);
    const pond = await backdoor<{ id: number }>('spot', { user_id: anglers.owner.id, name: `Refusal Pond ${run}`, lat: 44.9,
      long: -93.1, visibility: 'public_spot', city: 'Stubhaven', state: 'Minnesota' });
    const reporter = await signedInPage(browser, anglers.reporter);
    await reporter.goto(`/spots/${pond.id}`);
    const card = reporter.locator('#bite_reports');
    const post = card.locator('[type="submit"]', { hasText: 'Post report' });

    await submitForm(reporter, post);
    await expect(card.getByText('Choose how the bite was.')).toBeVisible();
    await expect(reporter.locator('#own_bite_reports')).toHaveCount(0);

    await card.locator('label.m3-bite-choice', { hasText: 'Good' }).click();
    await submitForm(reporter, post);
    await expectFlash(reporter, 'Bite report posted.');
    const rows = reporter.locator('#own_bite_reports .m3-bite-report');
    await expect(rows).toHaveCount(1);

    await card.locator('label.m3-bite-choice', { hasText: 'Hot' }).click();
    await submitForm(reporter, post);
    await expect(card.getByText('You reported this spot in the last 6 hours')).toBeVisible();
    await expect(rows).toHaveCount(1);
    await expect(rows.first()).toContainText('Good');

    reporter.once('dialog', (dialog) => dialog.dismiss());
    await rows.first().getByRole('button', { name: 'Delete' }).click();
    await reporter.reload();
    await expect(rows).toHaveCount(1);
  });

  // S2F-091: "Recent bite reports" on a spot page, crew only (flag
  // spot_bite_reports). B reports on C's public spot; A follows B and sees it,
  // C owns the spot and sees it, D (follows nobody) sees no section. A reports
  // it and C no longer sees it.
  test('bite reports: a follower and the spot owner see a crew report, a stranger does not, reporting hides it', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'follower', follows: ['reporter'] }, { key: 'reporter' }, { key: 'owner' },
      { key: 'stranger' }]);
    const pier = await backdoor<{ id: number }>('spot', { user_id: anglers.owner.id, name: `Crew Pier ${run}`, lat: 45.123456,
      long: -93.654321, visibility: 'public_spot', city: 'Stubhaven', state: 'Minnesota' });
    const spotPath = `/spots/${pier.id}`;

    // B posts a hot bite with an ice thickness on C's spot.
    const reporter = await signedInPage(browser, anglers.reporter);
    await reporter.goto(spotPath);
    const form = reporter.locator('#bite_reports');
    await form.locator('label.m3-bite-choice', { hasText: 'Hot' }).click();
    const note = `Perch on waxies ${run}`;
    await typeInto(reporter, '#bite_reports md-outlined-text-field[name="spot_report[note]"]', note);
    await typeInto(reporter, '#bite_reports md-outlined-text-field[name="spot_report[ice_thickness_in]"]', '7');
    await submitForm(reporter, form.locator('[type="submit"]', { hasText: 'Post report' }));
    await expectFlash(reporter, 'Bite report posted.');
    // Their own report is in their own list, not repeated as crew news.
    await expect(reporter.locator('#own_bite_reports')).toContainText(note);
    await expect(reporter.locator('#crew_bite_reports')).toHaveCount(0);

    // A follows B: the crew panel, with B's name linking to B's profile.
    const follower = await signedInPage(browser, anglers.follower);
    await follower.goto(spotPath);
    const crew = follower.locator('#crew_bite_reports');
    await expect(crew.getByText('Recent bite reports')).toBeVisible();
    await expect(crew.getByText('Bite reports from anglers you follow, and from anyone on a spot you own, in the last 7 days.'))
      .toBeVisible();
    const item = crew.locator('.m3-bite-report');
    await expect(item).toHaveCount(1);
    await expect(item).toContainText('Hot');
    await expect(item).toContainText('today');
    await expect(item).toContainText(note);
    await expect(item).toContainText(/Ice: 7 in \(angler-reported, [A-Z][a-z]{2} \d{1,2}\)/);
    await expect(item).toContainText('Not a safety guarantee. Check ice conditions with your state agency before going out.');
    expect(await crew.innerText()).not.toMatch(/\b(safe|verified|confirmed)\b/i);
    await expect(item.locator(`a[href="/profiles/${anglers.reporter.id}"]`)).toContainText(/reporter/i);
    // No coordinates, map or spot link in the panel.
    const panel = await crew.innerHTML();
    expect(panel).not.toMatch(/45\.12|93\.65|Stubhaven|leaflet|data-controller="map"/i);
    await expect(crew.locator('a')).toHaveCount(1);

    // C owns the spot and sees it too.
    const owner = await signedInPage(browser, anglers.owner);
    await owner.goto(spotPath);
    await expect(owner.locator('#crew_bite_reports .m3-bite-report')).toContainText(note);

    // D follows nobody and owns nothing here: no section at all.
    const stranger = await signedInPage(browser, anglers.stranger);
    await stranger.goto(spotPath);
    await expect(stranger.locator('#bite_reports')).toBeVisible();
    await expect(stranger.locator('#crew_bite_reports')).toHaveCount(0);
    expect(await stranger.content()).not.toContain(note);

    // A reports it: it leaves A's page at once, and C no longer sees it.
    await item.locator('summary.m3-report-btn').click();
    await item.locator('select.m3-report__select').selectOption('Spam');
    await item.getByRole('button', { name: /submit report/i }).click();
    await expect(item).toHaveCount(0);
    await expectFlash(follower, /reported and hidden while we review it/i);
    await owner.reload();
    await expect(owner.locator('#crew_bite_reports')).toHaveCount(0);
    expect(await owner.content()).not.toContain(note);
  });

  // S2F-042: in a hot bite, each tap's "Logged ..." snackbar used to stack in
  // #flash for five seconds and cover the Other "Log" button and "Done".
  test('bite mode: fast taps leave the Log and Done buttons clickable', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: `Fast Bite ${run}`, lat: 28.4,
      long: -81.3, visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    // Three species of this run, each caught here yesterday, become the top
    // three buttons (the e2e catalog holds one species of the fallback list).
    const planted = await backdoor<string[]>('bite_history', { run, user_id: anglers.angler.id, spot_id: spot.id, count: 3 });
    const angler = await signedInPage(browser, anglers.angler);

    await angler.goto(`/catches/bite?spot_id=${spot.id}`);
    const tally = angler.locator('#bite_tally');
    const lastAction = tally.locator('.m3-bite-mode__last-action');
    await expect(tally).toContainText('No fish yet this session');
    await expect(lastAction).toHaveCount(0);

    // Three different species (the top three buttons), so the three-second
    // double-tap guard swallows none; each waits only for its own tally update.
    const buttons = angler.locator('.m3-bite-mode__species').getByRole('button');
    await expect(buttons).toHaveCount(3);
    const names = (await buttons.allInnerTexts()).map((name) => name.trim());
    expect(names).toEqual(planted);
    const sorted = [...names].sort();
    for (const index of names.keys()) {
      await buttons.nth(index).click();
      // Equal counts list by name (BiteModeSession#tally).
      const counted = sorted.filter((other) => names.slice(0, index + 1).includes(other));
      await expect(tally).toContainText(`${counted.map((other) => `1 ${other}`).join(', ')} this session`);
    }

    // Then one more through "Other species".
    await angler.locator('.m3-bite-mode__other summary').click();
    await angler.locator('.m3-bite-mode__other select[name="fish_id"]').selectOption({ label: species });
    const log = angler.locator('.m3-bite-mode__other').getByRole('button', { name: 'Log' });
    await log.click();
    await expect(tally).toContainText(`1 ${species}`);

    // No snackbar, nothing on top of Log or Done, and one confirmation line.
    // Counted once, not retried: a retrying assertion would wait out the
    // snackbars' five seconds and pass on the old pile-up.
    expect(await angler.locator('#flash .m3-snackbar').count()).toBe(0);
    await log.click({ trial: true, timeout: 2_000 });
    const done = angler.getByRole('link', { name: /done/i });
    await done.click({ trial: true, timeout: 2_000 });
    await expect(lastAction).toHaveCount(1);
    await expect(lastAction).toHaveText(`Logged ${species}.`);

    // A real Log right away still lands: the next fish (a species not yet
    // logged, so the double-tap guard has nothing to say) is not blocked.
    const select = angler.locator('.m3-bite-mode__other select[name="fish_id"]');
    const next = (await select.locator('option').allInnerTexts()).map((name) => name.trim())
      .find((name) => name && !names.includes(name) && name !== species) as string;
    await select.selectOption({ label: next });
    await log.click({ timeout: 2_000 });
    await expect(tally).toContainText(`1 ${next}`);
    await expect(lastAction).toHaveText(`Logged ${next}.`);
    await expect(angler.locator('#flash .m3-snackbar')).toHaveCount(0);
  });

  // S2F-060: an owner's spot page says what has worked there, from their own
  // catches only, once they have logged three; before that it asks for more.
  test('spot patterns: log three catches at my spot and see what works here', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const spotName = `Pattern Point ${run}`;
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: spotName, lat: 28.4, long: -81.3,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const angler = await signedInPage(browser, anglers.angler);
    const panel = angler.locator('#spot_patterns');

    // One catch from the normal form, choosing the spot in the select.
    const logCatch = async (options: { bait: string; length?: string }) => {
      const select = angler.locator('md-outlined-select[name="catch[spot_id]"]');
      await chooseOption(select, select.locator('md-select-option').filter({ hasText: spotName }));
      const picker = angler.locator('.m3-combobox');
      await picker.locator('md-outlined-text-field').click();
      await picker.locator('md-outlined-text-field').pressSequentially(species);
      await picker.locator('[role="option"]').filter({ hasText: species }).click();
      await angler.locator('.m3-catch-details__summary').click();
      // S2F-100: from the second catch on, the field holds the last bait here.
      await typeInto(angler, '#catch_bait_used', options.bait, { clear: true });
      if (options.length) await typeInto(angler, '#catch_length', options.length);
      await submitForm(angler, angler.locator('form[action="/catches"] md-filled-button[type="submit"]'));
      await expectFlash(angler, 'Catch was successfully logged.');
    };

    // No catches yet: the empty state, and its button opens the catch form.
    await angler.goto(`/spots/${spot.id}`);
    await expect(panel).toContainText('Log 3 catches here to see your patterns');
    await expect(panel).toContainText("You've logged 0 here");
    await panel.getByRole('link', { name: /log a catch here/i }).click();
    await expect(angler).toHaveURL(new RegExp(`/catches/new\\?from=spot_patterns&spot_id=${spot.id}$`));
    await logCatch({ bait: 'Green Pumpkin Senko' });

    await angler.goto(`/spots/${spot.id}`);
    await expect(panel).toContainText("You've logged 1 here");
    await expect(panel).not.toContainText('Top species');

    for (const options of [{ bait: '  green pumpkin  senko', length: '18' }, { bait: 'Spinnerbait' }]) {
      await angler.goto('/catches/new');
      await logCatch(options);
    }

    // Three catches: the panel, and no empty state.
    await angler.goto(`/spots/${spot.id}`);
    await angler.reload();
    await expect(panel.getByText('What works here')).toBeVisible();
    await expect(panel).toContainText('Your 3 catches here');
    await expect(panel).toContainText(`${species} (3)`);
    await expect(panel).toContainText('Green pumpkin senko (2), Spinnerbait (1)');
    await expect(panel).toContainText('Best months');
    await expect(panel).toContainText(`Personal best here: 18 in ${species}`);
    // "today" unless the form was filled just before midnight UTC.
    await expect(panel).toContainText(/Last catch\s+(today|less than a minute ago|1 minute ago)/);
    await expect(panel).not.toContainText('Log 3 catches here');
  });

  test('spot patterns: log a catch here preselects the spot', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const spotName = `Preselect Point ${run}`;
    // A second own spot, so "selected" can't just mean "the only option".
    await backdoor('spot', { user_id: anglers.angler.id, name: `Other Cove ${run}`, lat: 28.5, long: -81.4,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: spotName, lat: 28.4, long: -81.3,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const angler = await signedInPage(browser, anglers.angler);
    const panel = angler.locator('#spot_patterns');

    await angler.goto(`/spots/${spot.id}`);
    await expect(panel).toContainText("You've logged 0 here");
    await panel.getByRole('link', { name: /log a catch here/i }).click();
    await expect(angler).toHaveURL(new RegExp(`/catches/new\\?from=spot_patterns&spot_id=${spot.id}$`));
    // S2F-062: the form carries the link's marker, outside catch[...].
    await expect(angler.locator('form[action="/catches"] input[type="hidden"][name="from"]')).toHaveValue('spot_patterns');

    // The spot is already chosen in "Where did you catch it?".
    const select = angler.locator('md-outlined-select[name="catch[spot_id]"]');
    await expect(select.locator('md-select-option[selected]')).toHaveCount(1);
    await expect(select.locator('md-select-option[selected]')).toContainText(spotName);
    await expect(select).toHaveJSProperty('value', String(spot.id));

    // Save without touching the spot.
    const picker = angler.locator('.m3-combobox');
    await picker.locator('md-outlined-text-field').click();
    await picker.locator('md-outlined-text-field').pressSequentially(species);
    await picker.locator('[role="option"]').filter({ hasText: species }).click();
    await submitForm(angler, angler.locator('form[action="/catches"] md-filled-button[type="submit"]'));
    await expectFlash(angler, 'Catch was successfully logged.');

    await angler.goto(`/spots/${spot.id}`);
    await expect(panel).toContainText("You've logged 1 here");
  });

  // S2F-220 (spot_light_times): the server works out the moments, the page
  // shows them in the phone's own zone. The server clock is real, so each text
  // is compared with its own datetime attribute formatted for that zone.
  test('light and moon: today and tomorrow in the phone\'s time zone', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }, { key: 'chicago' }, { key: 'tokyo' }]);
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.owner.id, name: `Dawn Bay ${run}`, lat: 46.87, long: -94.42,
      visibility: 'public_spot', city: 'Stubhaven', state: 'Minnesota' });
    const plain = (text: string | null) => (text ?? '').replace(/\s+/g, ' ').trim();

    const clocks: Record<string, string>[] = [];
    for (const [angler, timeZone] of [[anglers.chicago, 'America/Chicago'], [anglers.tokyo, 'Asia/Tokyo']] as const) {
      const page = await signedInPage(browser, angler, { timezoneId: timeZone });
      const dateThere = (date: Date) => date.toLocaleDateString('en-US', { timeZone });
      const before = dateThere(new Date());
      await page.goto(`/spots/${spot.id}`);
      const card = page.locator('#light_times');
      await expect(card.getByText("Times are in your device's time zone.")).toBeVisible();
      const days = card.locator('[data-noon]:visible');
      await expect(days).toHaveCount(2);
      await expect(days.nth(0)).toContainText('Today');
      await expect(days.nth(1)).toContainText('Tomorrow');
      for (const label of ['First light', 'Sunrise', 'Sunset', 'Last light', /[A-Z][a-z]+ [a-z]+, about \d+% lit/]) {
        await expect(days.nth(0)).toContainText(label);
        await expect(days.nth(1)).toContainText(label);
      }
      // Today is the date on this phone (either one, if midnight just passed).
      const noon = new Date((await days.nth(0).getAttribute('data-noon')) as string);
      expect([before, dateThere(new Date())]).toContain(dateThere(noon));

      const shown = Object.fromEntries(await card.locator('time').evaluateAll((times) =>
        times.map((time) => [(time as HTMLTimeElement).dateTime, time.textContent])));
      expect(Object.keys(shown).length).toBeGreaterThanOrEqual(8);
      for (const [moment, text] of Object.entries(shown)) {
        expect(plain(text), `${moment} in ${timeZone}`)
          .toBe(plain(new Date(moment).toLocaleTimeString('en-US', { timeZone, hour: 'numeric', minute: '2-digit' })));
      }
      clocks.push(shown);
      await expectFitsScreen(page);
    }

    // The same moments, read on two phones, are different clock times.
    const [chicago, tokyo] = clocks;
    const shared = Object.keys(chicago).filter((moment) => moment in tokyo);
    expect(shared.length).toBeGreaterThan(0);
    for (const moment of shared) expect(plain(chicago[moment])).not.toBe(plain(tokyo[moment]));
  });

  // S2F-150 (personal_bests): the logbook marks the angler's best measured
  // catch of a species once there are two, and a save that beats it says so.
  test('personal bests: a bigger crappie says new personal best, its card gets the PB chip and the old one loses it', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const angler = await signedInPage(browser, anglers.angler);
    const cards = angler.locator('turbo-frame[id^="catch_"]');
    // The card prints the stored float ("12.0 in").
    const card = (length: string) => cards.filter({ hasText: new RegExp(`· ${length}(\\.0)? in\\b`) });
    const chip = (scope: Locator) => scope.getByLabel(`Personal best ${species}`);

    // Logged from the logbook's own form, so the page stays put and the
    // stream updates the cards in place.
    const logCatch = async (length: string, flash: string | RegExp) => {
      await angler.getByRole('link', { name: /log a catch|log your first catch/i }).first().click();
      const picker = angler.locator('.m3-combobox');
      await picker.locator('md-outlined-text-field').click();
      await picker.locator('md-outlined-text-field').pressSequentially(species);
      await picker.locator('[role="option"]').filter({ hasText: species }).click();
      await angler.locator('.m3-catch-details__summary').click();
      await typeInto(angler, '#catch_length', length);
      await submitForm(angler, angler.locator('form[action="/catches"] md-filled-button[type="submit"]'));
      await expectFlash(angler, flash);
      await expect(card(length)).toHaveCount(1);
    };

    await navigate(angler, testInfo, '/catches');
    // The first measured catch has nothing to beat: no line, no chip.
    await logCatch('12', 'Catch was successfully logged.');
    await expect(angler.locator('#flash')).not.toContainText('personal best');
    await expect(chip(cards)).toHaveCount(0);

    // A smaller second one: still no line, and the 12 in card gains the chip in place.
    await logCatch('10', 'Catch was successfully logged.');
    await expect(angler.locator('#flash')).not.toContainText('personal best');
    await expect(chip(card('12'))).toBeVisible();
    await expect(chip(card('10'))).toHaveCount(0);

    // A bigger one: the line names the old record, the chip moves without a reload.
    await logCatch('15', new RegExp(`New personal best ${species}: 15 in \\(was 12 in, [A-Z][a-z]+ \\d{4}\\)\\.`));
    await expect(chip(card('15'))).toBeVisible();
    await expect(chip(card('15'))).toContainText('PB');
    await expect(chip(card('12'))).toHaveCount(0);
    await expect(chip(cards)).toHaveCount(1);

    // The same on a fresh load, and on the new PB's own page.
    await angler.reload();
    await expect(chip(cards)).toHaveCount(1);
    await expect(chip(card('15'))).toBeVisible();
    const pbPath = `/catches/${((await card('15').getAttribute('id')) as string).replace('catch_', '')}`;
    await angler.goto(pbPath);
    await expect(chip(angler.locator('.m3-spot-card'))).toBeVisible();
  });

  // S2F-151 (personal_bests): the logbook's "Your species" list counts every
  // species the angler logged and names the best of each.
  test('personal bests: Your species lists each species with its best catch', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const angler = await signedInPage(browser, anglers.angler);
    const cards = angler.locator('turbo-frame[id^="catch_"]');
    const section = angler.locator('details#your_species');

    const logCatch = async (name: string, length: string | null, count: number) => {
      await angler.getByRole('link', { name: /log a catch|log your first catch/i }).first().click();
      const picker = angler.locator('.m3-combobox');
      await picker.locator('md-outlined-text-field').click();
      await picker.locator('md-outlined-text-field').pressSequentially(name);
      await picker.locator('[role="option"]').filter({ hasText: name }).first().click();
      if (length) {
        await angler.locator('.m3-catch-details__summary').click();
        await typeInto(angler, '#catch_length', length);
      }
      await submitForm(angler, angler.locator('form[action="/catches"] md-filled-button[type="submit"]'));
      await expectFlash(angler, 'Catch was successfully logged.');
      await expect(cards).toHaveCount(count);
    };

    // No catches: the empty state, no section.
    await navigate(angler, testInfo, '/catches');
    await expect(angler.getByText('No catches logged yet')).toBeVisible();
    await expect(section).toHaveCount(0);

    await logCatch(species, '14', 1);
    await logCatch(species, null, 2);
    await logCatch('Walleye', null, 3);

    // A fresh load: closed, two species, then each row once opened.
    await angler.reload();
    await expect(section.locator('summary')).toHaveText(/Your species · 2/);
    await expect(section).not.toHaveAttribute('open', /.*/);
    await section.locator('summary').click();
    await expect(section).toHaveAttribute('open', /.*/);
    const rows = section.locator('li.m3-species-summary__row');
    await expect(rows).toHaveCount(2);
    const measured = rows.filter({ hasText: species });
    await expect(measured).toContainText('2 catches');
    await expect(measured).toContainText(/Best: 14 in · — · [A-Z][a-z]{2} \d{1,2}, \d{4}/);
    const walleye = rows.filter({ hasText: 'Walleye' });
    await expect(walleye).toContainText('1 catch');
    await expect(walleye).toContainText('No size logged yet');
    await expect(walleye.locator('a')).toHaveCount(0);

    // The measured row opens its best catch.
    await measured.getByRole('link', { name: species }).click();
    await expect(angler).toHaveURL(/\/catches\/\d+$/);
    await expect(angler.locator('.m3-spot-card')).toContainText('14');
    await expect(angler.locator('details#your_species')).toHaveCount(0);
  });

  // S2F-152 (personal_bests): a follower sees the PB chip on the angler's
  // public personal best in the feed, on the profile and on the catch page,
  // ranked on public catches only, and nothing of a private catch.
  test('personal bests: crew sees the PB chip on a public catch in the feed and on the profile, without the old record', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }, { key: 'crew', follows: ['angler'] }], { fish: true });
    const species = (fish as { name: string }).name;
    const angler = await signedInPage(browser, anglers.angler);
    const crew = await signedInPage(browser, anglers.crew);
    const chip = (scope: Locator) => scope.getByLabel(`Personal best ${species}`);
    const cardsOf = (page: Page) => page.locator('turbo-frame[id^="catch_"]').filter({ hasText: species });
    const card = (page: Page, length: string) => cardsOf(page).filter({ hasText: new RegExp(`· ${length}(\\.0)? in\\b`) });

    const logCatch = async (length: string, share: boolean, flash: string | RegExp) => {
      await angler.getByRole('link', { name: /log a catch|log your first catch/i }).first().click();
      const picker = angler.locator('.m3-combobox');
      await picker.locator('md-outlined-text-field').click();
      await picker.locator('md-outlined-text-field').pressSequentially(species);
      await picker.locator('[role="option"]').filter({ hasText: species }).click();
      await angler.locator('.m3-catch-details__summary').click();
      await typeInto(angler, '#catch_length', length);
      if (share) await angler.locator('md-checkbox[name="catch[public]"]').click();
      await submitForm(angler, angler.locator('form[action="/catches"] md-filled-button[type="submit"]'));
      await expectFlash(angler, flash);
      await expect(card(angler, length)).toHaveCount(1);
    };

    // A public 13 in, a private 14 in, then a public 15 in: the owner's notice
    // names the private record, which the crew never sees.
    await navigate(angler, testInfo, '/catches');
    await logCatch('13', true, 'Catch was successfully logged.');
    await logCatch('14', false, 'Catch was successfully logged.');
    await logCatch('15', true, new RegExp(`New personal best ${species}: 15 in \\(was 14 in,`));
    await expect(chip(card(angler, '15'))).toBeVisible();

    const expectChipOnlyOn15 = async (path: string) => {
      await crew.goto(path);
      await expect(chip(card(crew, '15'))).toBeVisible();
      await expect(chip(card(crew, '15'))).toContainText('PB');
      await expect(chip(card(crew, '13'))).toHaveCount(0);
      await expect(chip(crew.locator('body'))).toHaveCount(1);
      const html = await crew.content();
      expect(html, `${path} must not show the private 14 in catch`).not.toMatch(/14(\.0)? in\b/);
      expect(html, `${path} must not name the old record`).not.toContain('(was ');
    };

    await expectChipOnlyOn15('/feed?type=catches');
    await expectChipOnlyOn15(`/profiles/${anglers.angler.id}?type=catches`);
    await expectChipOnlyOn15(`/profiles/${anglers.angler.id}`);

    const pbPath = `/catches/${((await card(crew, '15').getAttribute('id')) as string).replace('catch_', '')}`;
    await crew.goto(pbPath);
    await expect(chip(crew.locator('.m3-spot-card'))).toBeVisible();
    expect(await crew.content()).not.toMatch(/14(\.0)? in\b/);
  });

  // S2F-100 (smart_catch_form): the second "Log a catch" opens with the species
  // on top, the spot of the last catch and its bait, so it saves in two taps.
  test('smart catch form: usual species, last spot and bait are filled in, and the catch saves in two taps', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const { id: fishId, name: species } = fish as { id: number; name: string };
    const nameA = `Senko Shoal ${run}`;
    const nameB = `Chatter Bay ${run}`;
    const spotA = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: nameA, lat: 28.4, long: -81.3,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const spotB = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: nameB, lat: 28.5, long: -81.4,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const angler = await signedInPage(browser, anglers.angler);
    const select = angler.locator('md-outlined-select[name="catch[spot_id]"]');
    const option = (name: string) => select.locator('md-select-option').filter({ hasText: name });
    const picker = angler.locator('.m3-combobox');
    const rows = picker.locator('[role="listbox"] > li');
    const bait = angler.locator('#catch_bait_used');
    const note = angler.locator('#catch_prefill_note');
    const save = angler.locator('form[action="/catches"] md-filled-button[type="submit"]');
    // S2F-101: what the server prefilled, in hidden fields outside catch[...].
    const prefillSpot = angler.locator('form[action="/catches"] input[type="hidden"][name="prefill[spot_id]"]');
    const prefillBait = angler.locator('form[action="/catches"] input[type="hidden"][name="prefill[bait]"]');

    // The first catch: nothing to go on yet, so the plain form.
    await angler.goto('/catches/new');
    await expect(picker.locator('.m3-combobox__group')).toHaveCount(0);
    await expect(select).toHaveJSProperty('value', '');
    await expect(note).toBeHidden();
    await expect(prefillSpot).toHaveCount(0);
    await expect(prefillBait).toHaveCount(0);
    await chooseOption(select, option(nameA));
    await picker.locator('md-outlined-text-field').click();
    await picker.locator('md-outlined-text-field').pressSequentially(species);
    await picker.locator('[role="option"]').filter({ hasText: species }).click();
    await angler.locator('.m3-catch-details__summary').click();
    await typeInto(angler, '#catch_bait_used', 'Wacky Senko');
    await submitForm(angler, save);
    await expectFlash(angler, 'Catch was successfully logged.');

    // An earlier catch at the second spot, with its own bait.
    await backdoor('recent_catch', { user_id: anglers.angler.id, spot_id: spotB.id, fish_id: fishId,
      bait: 'Chatterbait', minutes_ago: 60 });

    // Reopened: the species under Your usual, the last spot and its bait, and
    // the line naming both (the details expander stays closed).
    await angler.goto('/catches/new');
    await expect(select).toHaveJSProperty('value', String(spotA.id));
    await expect(bait).toHaveJSProperty('value', 'Wacky Senko');
    await expect(note).toBeVisible();
    await expect(note).toContainText(`Spot from your last catch: ${nameA}.`);
    await expect(note).toContainText('Bait from your last catch there: Wacky Senko.');
    await expect(prefillSpot).toHaveValue(String(spotA.id));
    await expect(prefillBait).toHaveValue('Wacky Senko');
    await picker.locator('md-outlined-text-field').click();
    await expect(rows.nth(0)).toHaveText('Your usual');
    await expect(rows.nth(1)).toHaveText(species);
    await expect(picker.locator('[role="option"]').filter({ hasText: species })).toHaveCount(1);

    // Two taps: the usual species, then Save.
    await rows.nth(1).click();
    await submitForm(angler, save);
    await expectFlash(angler, 'Catch was successfully logged.');
    await angler.goto('/catches');
    const logged = angler.locator('turbo-frame[id^="catch_"]').filter({ hasText: species });
    await expect(logged.filter({ hasText: 'Wacky Senko' })).toHaveCount(2);
    await expect(logged.filter({ hasText: 'Chatterbait' })).toHaveCount(1);

    // Another spot: an untouched bait follows it and the spot line goes; a
    // typed bait stays put when the spot changes back.
    await angler.goto('/catches/new');
    await expect(bait).toHaveJSProperty('value', 'Wacky Senko');
    await chooseOption(select, option(nameB));
    await expect(select).toHaveJSProperty('value', String(spotB.id));
    await expect(bait).toHaveJSProperty('value', 'Chatterbait');
    await expect(note).toContainText('Bait from your last catch there: Chatterbait.');
    await expect(note.locator('[data-catch-prefill-target="spotNote"]')).toBeHidden();
    // The spot switch leaves the record of what was prefilled alone.
    await expect(prefillSpot).toHaveValue(String(spotA.id));
    await expect(prefillBait).toHaveValue('Wacky Senko');
    await angler.locator('.m3-catch-details__summary').click();
    await typeInto(angler, '#catch_bait_used', 'Topwater Frog', { clear: true });
    await chooseOption(select, option(nameA));
    await expect(select).toHaveJSProperty('value', String(spotA.id));
    await expect(bait).toHaveJSProperty('value', 'Topwater Frog');
  });

  test('recast: a recast reaches the recaster\'s crew, survives a reload, and undoing it takes it back', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    // The watcher follows the recaster only, so the post can reach the watcher's
    // feed by the recast alone, never by following its author.
    const { anglers } = await seedAnglers(run, [{ key: 'author' }, { key: 'recaster' }, { key: 'watcher', follows: ['recaster'] }]);
    const body = `Recast me ${run}`;
    const post = await backdoor<{ id: number }>('post', { user_id: anglers.author.id, body });
    const recaster = await signedInPage(browser, anglers.recaster);
    const watcher = await signedInPage(browser, anglers.watcher);
    const watcherCard = watcher.locator('.m3-post-card').filter({ hasText: body });

    await watcher.goto('/feed?type=posts');
    await expect(watcherCard).toHaveCount(0);

    await recaster.goto(`/posts/${post.id}`);
    const card = recaster.locator('.m3-post-card').filter({ hasText: body });
    await card.getByRole('button', { name: /^Recast, 0 recasts/ }).click();
    await expect(card.getByRole('button', { name: /^Undo recast, 1 recast/ })).toBeVisible();
    await expectNoBrokenFrame(recaster);
    await recaster.reload();
    await expect(card.getByRole('button', { name: /^Undo recast, 1 recast/ })).toBeVisible();

    await watcher.reload();
    await expect(watcherCard).toBeVisible();
    await expect(watcherCard).toContainText(/recast this/i);

    await card.getByRole('button', { name: /^Undo recast/ }).click();
    await expect(card.getByRole('button', { name: /^Recast, 0 recasts/ })).toBeVisible();
    await watcher.reload();
    await expect(watcherCard).toHaveCount(0);
  });

  test('unsubscribe: the signed link in a notification mail opts the angler out, signed out; the typed form still works, any letter case', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'author' }, { key: 'fan' }, { key: 'reader' }]);
    const stranger = `j-${run}-stranger@example.test`;
    expect(await backdoor('email_enrolled', { emails: [anglers.author.email] })).toEqual({ [anglers.author.email]: true });

    // A follow sends the author a mail, and its footer carries the signed
    // one-click link (S2F-014, signed_unsubscribe is on in test).
    const fan = await signedInPage(browser, anglers.fan);
    await fan.goto(`/profiles/${anglers.author.id}`);
    await fan.locator('.m3-profile-header').getByRole('button', { name: /^(person_add\s*)?follow$/i }).click();
    await expect(fan.locator('.m3-profile-header').getByRole('button', { name: /following/i })).toBeVisible();
    const mail = await waitForMail(anglers.author.email, /first follower/i);
    const link = mail.body.match(/https?:\/\/[^\s"'<>]+\/unsubscribe\?token=[^\s"'<>]+/);
    expect(link, 'the mail footer links to the signed unsubscribe page').toBeTruthy();

    // The reader follows it signed out (mail opens in a browser with no session).
    const visitor = await (await newVisitor(browser)).newPage();
    const url = new URL(link![0].replace(/&amp;/g, '&'));
    await visitor.goto(url.pathname + url.search);
    await expect(visitor.getByText(/all spot2fish emails/i)).toBeVisible();
    expect(await backdoor('email_enrolled', { emails: [anglers.author.email] })).toEqual({ [anglers.author.email]: true });
    await visitor.getByRole('button', { name: /^unsubscribe$/i }).click();
    await expect(visitor.getByRole('heading', { name: /you're unsubscribed/i })).toBeVisible();
    expect(await backdoor('email_enrolled', { emails: [anglers.author.email] })).toEqual({ [anglers.author.email]: false });

    // The typed-address form at /email_enroll still opts a member out, any letter case.
    await visitor.goto('/email_enroll');
    await expect(visitor.getByRole('heading', { name: /unsubscribe from emails/i })).toBeVisible();
    await visitor.locator('#email').fill(`  ${anglers.reader.email.toUpperCase()} `);
    await visitor.getByRole('button', { name: /^unsubscribe$/i }).click();
    await expect(visitor).toHaveURL(/\/$/);
    await expectFlash(visitor, /successfully unsubscribed/i);
    expect(await backdoor('email_enrolled', { emails: [anglers.reader.email] })).toEqual({ [anglers.reader.email]: false });

    // An address we do not know is kept as opted out, so no later import re-enrols it.
    await visitor.goto('/email_enroll');
    await visitor.locator('#email').fill(stranger);
    await visitor.getByRole('button', { name: /^unsubscribe$/i }).click();
    await expectFlash(visitor, /successfully unsubscribed/i);
    expect(await backdoor('email_enrolled', { emails: [stranger] })).toEqual({ [stranger]: false });
  });

  test('signed unsubscribe: the page\'s button opts out of one email type and shows the result, signed out', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'member' }]);
    const { path } = await backdoor<{ path: string }>('unsubscribe_link', { user_id: anglers.member.id, type: 'winback' });

    // Opening the link (as a mail scanner would) changes nothing.
    const visitor = await (await newVisitor(browser)).newPage();
    await visitor.goto(path);
    await expect(visitor.getByRole('heading', { name: /^unsubscribe$/i })).toBeVisible();
    await expect(visitor.getByText(/reminders about your saved spots and catches/i)).toBeVisible();
    expect(await backdoor('email_preferences', { user_id: anglers.member.id }))
      .toEqual({ email_enrolled: true, email_opt_outs: [] });

    // Turbo Drive submits the button; the result must appear in the page.
    await visitor.getByRole('button', { name: /^unsubscribe$/i }).click();
    await expect(visitor.getByRole('heading', { name: /you're unsubscribed/i })).toBeVisible();
    await expect(visitor.getByRole('button', { name: /^unsubscribe$/i })).toHaveCount(0);
    expect(await backdoor('email_preferences', { user_id: anglers.member.id }))
      .toEqual({ email_enrolled: true, email_opt_outs: ['winback'] });
  });

  // A tracked head asset that only some layouts load makes Turbo throw away the
  // page it fetched and load it again; the first request used up the flash, so
  // the notice vanished (S2F-136). One document request for /, notice shown.
  test('landing-page notices: signing out from Account settings shows "Signed out successfully." on / after a single page load', async ({ browser }, testInfo) => {
    const { anglers } = await seedAnglers(runId(testInfo), [{ key: 'signout' }]);
    const page = await signedInPage(browser, anglers.signout);
    await page.goto('/users/edit');

    const origin = new URL(page.url()).origin;
    const landingLoads: string[] = [];
    page.on('request', (request) => {
      const url = new URL(request.url());
      // Turbo follows the sign-out redirect inside its form fetch and renders
      // that response, so the single load of / is a fetch; the reload this
      // test exists for would add a document request.
      if (['document', 'fetch'].includes(request.resourceType()) && url.origin === origin && url.pathname === '/') {
        landingLoads.push(`${request.method()} ${request.resourceType()}`);
      }
    });

    await page.getByRole('button', { name: /sign out/i }).click();
    await expect(page).toHaveURL(`${origin}/`);
    await expectFlash(page, 'Signed out successfully.');
    expect(landingLoads).toHaveLength(1);
  });

  // QA (S2F-136, criterion 5) at both widths: abraham.js is untracked, so the
  // move from /admin (no tour runtime) to the feed is a Turbo visit that appends
  // the runtime late. The inline tour script must skip instead of throwing; the
  // tour opens on the next full load. On mobile the Feed link is in the drawer.
  test('landing-page notices: an admin with the tour pending goes from /admin to the feed by a Turbo visit without a script error, and the tour opens on the next full load', async ({ browser }, testInfo) => {
    const { anglers } = await seedAnglers(runId(testInfo), [{ key: 'boss', admin: true, tour: false }]);
    const page = await signedInPage(browser, anglers.boss);
    const errors: string[] = [];
    page.on('pageerror', (error) => errors.push(error.message));
    await page.goto('/admin');
    await expect(page.locator('.admin__main')).toBeVisible();

    const origin = new URL(page.url()).origin;
    const feedDocuments: string[] = [];
    page.on('request', (request) => {
      const url = new URL(request.url());
      if (request.resourceType() === 'document' && url.origin === origin && url.pathname === '/feed') {
        feedDocuments.push(request.url());
      }
    });

    if (isMobile(testInfo)) {
      await page.locator('.m3-app-bar__menu').click();
      await page.locator('#nav-drawer a[href="/feed"]').click();
    } else {
      await page.locator('.m3-app-bar__nav a[href="/feed"]').click();
    }
    await expect(page).toHaveURL(`${origin}/feed`);
    await expect(page.locator("[aria-label='Filter feed by type']")).toBeVisible();
    await page.waitForTimeout(1000); // sleep-ok: proving no error and no tour on the Turbo visit needs a wait
    expect(errors).toEqual([]);
    expect(feedDocuments, 'the move to the feed was a Turbo visit, not a reload').toEqual([]);
    await expect(page.locator('.shepherd-element')).toHaveCount(0);

    await page.goto('/feed');
    await expect(page.locator('.shepherd-element').filter({ hasText: 'Welcome aboard!' })).toBeVisible();
    expect(errors).toEqual([]);
  });

  // The iOS shell is the same Rails pages under a user agent saying "Turbo
  // Native": Rails then renders the `:app` variant (application.html+app.erb),
  // with no web app bar or bottom nav (the shell draws its own tabs, so the
  // journey moves between pages with page.goto, as the tabs do), and Turbo
  // frames dropped (app_aware_frame_tag). The user agent, not the viewport,
  // picks the variant, so the journey runs the same at both viewports. The last
  // step opens the feed with the web user agent for the same angler and sees
  // the web nav, so the "no web nav" checks cannot pass on a page that never
  // renders nav at all.
  test('iOS app variant: with the Turbo Native user agent, sign in, open feed, spots, a spot, the More menu, Account settings and Skipper; no web nav is rendered', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'angler' }]);
    const spotName = `App Cove ${run}`;
    // Private and the angler's own; a city skips geocoding. Only the name is
    // asserted, never coordinates.
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: spotName, lat: '27.41',
      long: '-82.52', visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });

    const expectNativeChrome = async (page: Page, where: string) => {
      await expect(page.locator('body'), `${where}: body has the hotwire-native class`).toHaveClass(/(^|\s)hotwire-native(\s|$)/);
      await expect(page.locator('.m3-app-bar'), `${where}: no web app bar`).toHaveCount(0);
      await expect(page.locator('.m3-bottom-nav'), `${where}: no web bottom nav`).toHaveCount(0);
      await expectNoBrokenFrame(page);
    };
    const markSpot = (page: Page) => page.locator('.m3-fab--mark-spot');

    // Feed: sign in on /users/sign_in (the shared helper waits for /feed).
    const app = await signedInPage(browser, anglers.angler, { userAgent: NATIVE_USER_AGENT });
    expect(await app.evaluate(() => navigator.userAgent)).toContain('Turbo Native');
    await expect(app).toHaveURL(/\/feed$/);
    await expectNativeChrome(app, '/feed');
    await expect(app.locator("[aria-label='Filter feed by type']")).toBeVisible();
    await expect(markSpot(app)).toBeVisible();
    await expect(markSpot(app)).toContainText('Mark Spot');

    // Spots: the angler's own spot is listed, and opens to its name.
    await app.goto('/spots');
    await expectNativeChrome(app, '/spots');
    const card = app.locator('.m3-spot-card').filter({ hasText: spotName });
    await expect(card).toBeVisible();
    await card.locator(`a[href="/spots/${spot.id}"]`).first().click();
    await expect(app).toHaveURL(new RegExp(`/spots/${spot.id}$`));
    await expect(app.getByText(spotName).first()).toBeVisible();
    await expectNativeChrome(app, '/spots/:id');

    // More tab: /menu lists the destinations; Account settings offers the
    // in-app account deletion the App Store requires.
    await app.goto('/menu');
    await expectNativeChrome(app, '/menu');
    const menu = app.locator('.app-menu');
    for (const label of ['Catches', 'Trips', 'Edit Profile', 'Account settings']) {
      await expect(menu.locator('a.app-menu__item').filter({ hasText: label }).first()).toBeVisible();
    }
    await menu.locator('a.app-menu__item').filter({ hasText: 'Account settings' }).click();
    await expect(app).toHaveURL(/\/users\/edit$/);
    await expectNativeChrome(app, '/users/edit');
    await expect(app.getByRole('button', { name: /delete account/i })).toBeVisible();

    // Skipper opens with its prompt field; no prompt is sent. The Mark Spot
    // button is hidden here (show_mark_spot_fab?).
    await app.goto('/ai/fishing_guide');
    await expectNativeChrome(app, '/ai/fishing_guide');
    await expect(app.locator('md-outlined-text-field#prompt-input[label="Ask Skipper"]')).toBeVisible();
    await expect(markSpot(app)).toHaveCount(0);

    // Control: the same angler with the web user agent does get the web nav.
    const web = await signedInPage(browser, anglers.angler);
    await expect(web.locator('body')).not.toHaveClass(/(^|\s)hotwire-native(\s|$)/);
    if (isMobile(testInfo)) {
      await expect(web.locator('.m3-bottom-nav')).toBeVisible();
    } else {
      await expect(web.locator('.m3-app-bar__nav')).toBeVisible();
    }
  });

  // QA (S2F-131): the unhappy side of the app variant. A signed-out shell is
  // sent to the native sign-in screen (still no web nav), another angler's
  // private spot stays hidden under the native user agent (not listed, and a
  // direct link answers exactly like a missing id, without its name), and the More tab offers no Admin entry to a plain angler.
  test('iOS app variant: signed out goes to sign-in, another angler\'s private spot stays hidden, and the More menu has no Admin entry', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'owner' }, { key: 'other' }]);
    const hiddenName = `Hidden Inlet ${run}`;
    const hidden = await backdoor<{ id: number }>('spot', { user_id: anglers.owner.id, name: hiddenName, lat: '27.38',
      long: '-82.55', visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });

    const expectNativeChrome = async (page: Page, where: string) => {
      await expect(page.locator('body'), `${where}: body has the hotwire-native class`).toHaveClass(/(^|\s)hotwire-native(\s|$)/);
      await expect(page.locator('.m3-app-bar'), `${where}: no web app bar`).toHaveCount(0);
      await expect(page.locator('.m3-bottom-nav'), `${where}: no web bottom nav`).toHaveCount(0);
    };

    // Signed out: the shell's feed tab lands on the native sign-in screen.
    const guest = await (await newVisitor(browser, { userAgent: NATIVE_USER_AGENT })).newPage();
    await guest.goto('/feed');
    await expect(guest).toHaveURL(/\/users\/sign_in$/);
    await expectNativeChrome(guest, '/users/sign_in (signed out)');
    await expect(guest.locator('input[type="password"]').first()).toBeVisible();

    // Another angler under the native user agent: the private spot is neither
    // listed nor reachable by its id.
    const app = await signedInPage(browser, anglers.other, { userAgent: NATIVE_USER_AGENT });
    await app.goto('/spots');
    await expectNativeChrome(app, '/spots (other angler)');
    await expect(app.getByText(hiddenName)).toHaveCount(0);
    // A direct link answers exactly like an id that does not exist: back to
    // the spots list with "Record not found", the name never shown.
    for (const id of [hidden.id, 2_000_000_000]) {
      await app.goto(`/spots/${id}`);
      await expect(app, `/spots/${id === hidden.id ? ':private' : ':missing'} goes back to the list`).toHaveURL(/\/spots$/);
      await expect(app.getByText('Record not found').first()).toBeVisible();
      await expectNativeChrome(app, '/spots after a refused spot');
      await expect(app.getByText(hiddenName)).toHaveCount(0);
    }

    // More tab: a plain angler gets no Admin entry, but does get Sign Out.
    await app.goto('/menu');
    await expectNativeChrome(app, '/menu (plain angler)');
    const menu = app.locator('.app-menu');
    await expect(menu.locator('a.app-menu__item').filter({ hasText: 'Account settings' })).toBeVisible();
    await expect(menu.locator('a[href="/admin"]')).toHaveCount(0);
    await expect(menu.getByRole('button', { name: /sign out/i })).toBeVisible();

    // The owner, same user agent, does see and open it (so the hiding above is
    // about who asks, not a spot that never rendered).
    const owner = await signedInPage(browser, anglers.owner, { userAgent: NATIVE_USER_AGENT });
    await owner.goto(`/spots/${hidden.id}`);
    await expectNativeChrome(owner, '/spots/:id (owner)');
    await expect(owner.getByText(hiddenName).first()).toBeVisible();
  });

  // S2F-160 (catch_share_link): the page behind a link an angler sent. Its
  // button and header links are full page loads (turbo-root), so analytics on
  // the landing page never sees the link's address through the Back button.
  test('shared catch: a signed-out visitor opens the link and reaches sign-up', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const spot = await backdoor<{ id: number }>('spot', {
      user_id: anglers.angler.id, name: `Listed ${run}`, lat: '46.78123', long: '-92.10678', visibility: 'public_spot',
      city: 'Duluth', state: 'Minnesota',
    });
    const { path } = await backdoor<{ path: string }>('shared_catch', {
      user_id: anglers.angler.id, spot_id: spot.id, fish_id: fish!.id, notes: `Notes ${run}`,
    });

    const visitor = await (await newVisitor(browser)).newPage();
    const response = await visitor.goto(path);
    expect(response?.status()).toBe(200);
    const main = visitor.locator('main');
    await expect(main.getByRole('heading', { level: 1, name: fish!.name })).toBeVisible();
    await expect(main).toContainText('24 in');
    await expect(main).toContainText('5.5 lb');
    await expect(main).toContainText(anglers.angler.name);
    await expect(main).toContainText('Duluth, Minnesota');
    const html = await visitor.content();
    for (const secret of [`Listed ${run}`, `Notes ${run}`, '46.78', '92.10']) expect(html).not.toContain(secret);
    // Nothing is wider than the screen, on a phone too.
    await expectFitsScreen(visitor);
    // The page's own stylesheet is there and applied.
    await expect(visitor.locator('link[rel="stylesheet"][href*="/catch_share-"]')).toHaveCount(1);
    await expect(visitor.locator('.m3-catch-share')).toHaveCSS('text-align', 'center');

    await visitor.evaluate(() => { (window as Window & { sharePage?: boolean }).sharePage = true; });
    await main.getByRole('link', { name: 'Log your own catches on Spot2fish' }).click();
    await expect(visitor).toHaveURL(/\/\?ref=catch_share$/);
    await expect(visitor.locator('form[action="/users"]')).toBeVisible();
    expect(await visitor.evaluate(() => (window as Window & { sharePage?: boolean }).sharePage),
      'the move to the landing page was a full page load').toBeUndefined();
    await visitor.goBack();
    await expect(main.getByRole('heading', { level: 1, name: fish!.name })).toBeVisible();
  });

  // S2F-160's QA: a one-word place longer than the card is wide (this one is a
  // real lake) breaks inside the card instead of pushing the page sideways.
  test('shared catch: a very long one-word city stays inside the card', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const city = 'Chargoggagoggmanchauggagoggchaubunagungamaugg';
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const spot = await backdoor<{ id: number }>('spot', {
      user_id: anglers.angler.id, name: `Listed ${run}`, lat: '42.04123', long: '-71.84678', visibility: 'public_spot',
      city, state: 'Massachusetts',
    });
    const { path } = await backdoor<{ path: string }>('shared_catch', {
      user_id: anglers.angler.id, spot_id: spot.id, fish_id: fish!.id, notes: `Notes ${run}`,
    });

    const visitor = await (await newVisitor(browser)).newPage();
    expect((await visitor.goto(path))?.status()).toBe(200);
    await visitor.evaluate(async () => { await document.fonts.ready; });
    const facts = visitor.locator('.m3-catch-share__facts');
    await expect(facts).toContainText(`${city}, Massachusetts`);
    await expectFitsScreen(visitor);
    expect(await facts.evaluate((card) => card.scrollWidth - card.clientWidth), 'nothing sticks out of the card').toBe(0);
    // The label keeps its word whole: only the value gives way.
    const label = facts.locator('dt', { hasText: 'Place' });
    expect(await label.evaluate((dt) => dt.scrollWidth - dt.clientWidth)).toBe(0);
  });

  test('shared catch: turning the catch private kills the link', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const { id, path } = await backdoor<{ id: number; path: string }>('shared_catch', {
      user_id: anglers.angler.id, fish_id: fish!.id, notes: `Notes ${run}`,
    });
    const visitor = await (await newVisitor(browser)).newPage();
    expect((await visitor.goto(path))?.status()).toBe(200);

    const angler = await signedInPage(browser, anglers.angler);
    const setPublic = async (shared: boolean) => {
      await angler.goto(`/catches/${id}/edit`);
      const box = angler.locator('md-checkbox[name="catch[public]"]');
      await expect(box).toHaveJSProperty('checked', !shared);
      await box.click();
      await expect(box).toHaveJSProperty('checked', shared);
      await submitForm(angler, angler.locator(`form[action="/catches/${id}"] md-filled-button[type="submit"]`));
      await expectFlash(angler, 'Catch was successfully updated.');
    };

    await setPublic(false);
    expect((await visitor.goto(path))?.status()).toBe(404);
    await expect(visitor.getByRole('heading', { level: 1, name: /couldn.t find that page/i })).toBeVisible();
    expect(await visitor.content()).not.toContain(fish!.name);

    await setPublic(true);
    expect((await visitor.goto(path))?.status()).toBe(200);
    await expect(visitor.getByRole('heading', { level: 1, name: fish!.name })).toBeVisible();
  });

  // S2F-167: the post keeps no copy of the catch, which may turn private later.
  test('shared catch: a link pasted into a post shows a plain card and keeps nothing', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const { id, path } = await backdoor<{ id: number; path: string }>('shared_catch', {
      user_id: anglers.angler.id, fish_id: fish!.id, notes: `Notes ${run}`,
    });
    const angler = await signedInPage(browser, anglers.angler);
    await angler.goto('/feed'); // waits for the deferred bundle: an earlier click on the composer opens nothing
    const body = `Shared link ${run}`;
    await angler.locator('.m3-composer__trigger').click();
    await typeInto(angler, '#post_body', body);
    await typeInto(angler, '#post_link_url', new URL(path, angler.url()).href);
    await angler.locator('#post_composer md-filled-button[type="submit"]').click();

    const post = angler.locator('.m3-post-card').filter({ hasText: body });
    const card = post.locator('a.m3-post-card__link-card');
    const expectPlainCard = async () => {
      await expect(card.locator('.m3-post-card__link-title')).toHaveText('A catch shared on Spot2fish');
      await expect(card.locator('img, .m3-post-card__link-desc')).toHaveCount(0);
      await expect(post).not.toContainText('Loading preview');
      await expect(post).not.toContainText(fish!.name);
    };
    // Tapping the card leaves the feed where it is and opens a tab of its own.
    const openCard = async () => {
      const [tab] = await Promise.all([angler.context().waitForEvent('page'), card.click()]);
      await expect(tab).toHaveURL(new RegExp(`${path}$`));
      return tab;
    };
    await expectPlainCard();
    const open = await openCard();
    await expect(open.getByRole('heading', { level: 1, name: fish!.name })).toBeVisible();
    await open.close();

    await angler.goto(`/catches/${id}/edit`);
    const box = angler.locator('md-checkbox[name="catch[public]"]');
    await expect(box).toHaveJSProperty('checked', true);
    await box.click();
    await expect(box).toHaveJSProperty('checked', false);
    await submitForm(angler, angler.locator(`form[action="/catches/${id}"] md-filled-button[type="submit"]`));
    await expectFlash(angler, 'Catch was successfully updated.');

    await angler.goto('/feed?type=posts');
    await expectPlainCard();
    const closed = await openCard();
    await expect(closed.getByRole('heading', { level: 1, name: /couldn.t find that page/i })).toBeVisible();
  });

  // S2F-167: scripts of the app page (analytics) must not live on to see the
  // link's address. The page asks Turbo for a full load before it is shown.
  test('shared catch: a Turbo visit into the page is a full page load', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const { path } = await backdoor<{ path: string }>('shared_catch', { user_id: anglers.angler.id, fish_id: fish!.id });
    const page = await signedInPage(browser, anglers.angler);
    await page.goto('/feed'); // waits for the deferred bundle that sets window.Turbo
    type AppWindow = Window & { appPage?: boolean; Turbo: { visit: (url: string) => void } };
    const seen: string[] = [];
    await page.exposeFunction('reportAddress', (address: string) => { seen.push(address); });
    const visit = (to: string) => page.evaluate((url) => { (window as unknown as AppWindow).Turbo.visit(url); }, to);
    const marked = () => page.evaluate(() => (window as unknown as AppWindow).appPage);

    // What an analytics script does: report each address this document takes.
    await page.evaluate(() => {
      (window as unknown as AppWindow).appPage = true;
      const report = (window as unknown as { reportAddress: (address: string) => void }).reportAddress;
      for (const name of ['pushState', 'replaceState'] as const) {
        const original = history[name].bind(history);
        history[name] = (state, title, url) => { original(state, title, url); report(window.location.pathname); };
      }
    });
    // An ordinary visit keeps the document, so the marker can tell the two apart.
    await visit('/catches');
    await expect(page).toHaveURL(/\/catches$/);
    expect(await marked()).toBe(true);
    await expect.poll(() => seen).toContain('/catches');

    await visit(path);
    await expect(page.getByRole('heading', { level: 1, name: fish!.name })).toBeVisible();
    await expect(page).toHaveURL(new RegExp(`${path}$`));
    expect(await marked(), 'the visit was a full page load').toBeUndefined();
    expect(seen.filter((address) => address.startsWith('/c/')), 'the app page never held the address').toEqual([]);
  });

  test('shared catch: a private spot is only ever a secret spot', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const name = `Honey Hole ${run}`;
    const spot = await backdoor<{ id: number }>('spot', {
      user_id: anglers.angler.id, name, lat: '46.78123', long: '-92.10678', visibility: 'private_spot',
      city: 'Duluth', state: 'Minnesota',
    });
    const { path } = await backdoor<{ path: string }>('shared_catch', {
      user_id: anglers.angler.id, spot_id: spot.id, fish_id: fish!.id, notes: `Notes ${run}`,
    });

    // A stranger and the angler, who owns the spot, read the same words.
    const visitor = await (await newVisitor(browser)).newPage();
    const angler = await signedInPage(browser, anglers.angler);
    for (const page of [visitor, angler]) {
      expect((await page.goto(path))?.status()).toBe(200);
      await expect(page.locator('main')).toContainText('a secret spot');
      const html = await page.content();
      for (const secret of [name, 'Duluth', 'Minnesota', '46.78', '92.10']) expect(html).not.toContain(secret);
    }
  });

  // S2F-161. Adds a photo to a shared catch through its edit form, the way an
  // angler does, and waits for the screening verdict: the photo has its own
  // address under the link, a 404 until the verdict is in.
  async function addScreenedPhoto(angler: Page, visitor: Page, id: number, photoPath: string, photo: Buffer) {
    expect((await visitor.request.get(photoPath)).status(), 'no photo yet').toBe(404);
    await angler.goto(`/catches/${id}/edit`);
    await angler.locator('#catch_photo').setInputFiles({ name: 'secret-dock.png', mimeType: 'image/png', buffer: photo });
    await expect(angler.locator('.m3-photo-feedback')).toBeVisible();
    await submitForm(angler, angler.locator(`form[action="/catches/${id}"] md-filled-button[type="submit"]`));
    await expectFlash(angler, 'Catch was successfully updated.');
    await expect.poll(async () => (await visitor.request.get(photoPath)).status(),
      { message: 'the photo is served once screened', timeout: 30_000, intervals: [1000] }).toBe(200);
  }

  test('shared catch: the page and its preview show the screened photo', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const { id, path } = await backdoor<{ id: number; path: string }>('shared_catch', {
      user_id: anglers.angler.id, fish_id: fish!.id, notes: `Notes ${run}`,
    });
    const visitor = await (await newVisitor(browser)).newPage();
    const previews = visitor.locator('meta[property="og:image"], meta[name="twitter:image"]');
    await visitor.goto(path);
    await expect(visitor.locator('main img')).toHaveCount(0);
    for (const preview of await previews.all()) await expect(preview).toHaveAttribute('content', /logo_black/);

    const angler = await signedInPage(browser, anglers.angler);
    await addScreenedPhoto(angler, visitor, id, `${path}/photo`,
      pngFixture(`shared ${run}`, [30, 120, 200], { width: 1500, height: 1000 }));

    await visitor.goto(path);
    const photo = visitor.locator('main').getByRole('img', { name: `${fish!.name} caught by ${anglers.angler.name}` });
    await expect(photo).toBeVisible();
    await expect.poll(() => photo.evaluate((img: HTMLImageElement) => [img.naturalWidth, img.naturalHeight])).toEqual([1200, 800]);
    // Nothing is wider than the screen, on a phone too.
    await expectFitsScreen(visitor);
    await expect(previews).toHaveCount(2);
    const image = new URL(`${path}/photo`, visitor.url()).href;
    for (const preview of await previews.all()) await expect(preview).toHaveAttribute('content', image);
    const html = await visitor.content();
    for (const secret of ['active_storage', 'secret-dock']) expect(html).not.toContain(secret);

    const served = await visitor.request.get(image);
    expect(served.headers()['content-type']).toBe('image/jpeg');
    expect(served.headers()['content-disposition']).toContain('filename="catch.jpg"');
    expect(served.headers()['cache-control']).toContain('no-store');
  });

  test('shared catch: turning the catch private kills the photo URL', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const { id, path } = await backdoor<{ id: number; path: string }>('shared_catch', {
      user_id: anglers.angler.id, fish_id: fish!.id, notes: `Notes ${run}`,
    });
    const visitor = await (await newVisitor(browser)).newPage();
    const angler = await signedInPage(browser, anglers.angler);
    await addScreenedPhoto(angler, visitor, id, `${path}/photo`, pngFixture(`private ${run}`));
    expect((await visitor.goto(`${path}/photo`))?.status()).toBe(200);

    await angler.goto(`/catches/${id}/edit`);
    const box = angler.locator('md-checkbox[name="catch[public]"]');
    await expect(box).toHaveJSProperty('checked', true);
    await box.click();
    await submitForm(angler, angler.locator(`form[action="/catches/${id}"] md-filled-button[type="submit"]`));
    await expectFlash(angler, 'Catch was successfully updated.');

    // In the browser that has just shown it, and for anyone who asks.
    expect((await visitor.reload())?.status()).toBe(404);
    const answer = await visitor.request.get(`${path}/photo`);
    expect(answer.status()).toBe(404);
    expect(await answer.text()).toBe('');
  });

  // S2F-162. The owner's card for one catch in the logbook, and its Share button.
  const shareCard = (page: Page, id: number) => page.locator(`turbo-frame#catch_${id}`);
  const shareButton = (card: Locator, species: string) => card.getByRole('button', { name: `Share ${species}`, exact: true });

  const linkNote = 'Anyone with the link can see this catch. Private spots stay secret.';
  // Where each button of the card sits, measured from the card's own corner:
  // what a tap shows must not move one from under the finger.
  const buttonPlaces = (card: Locator) => card.evaluate((frame) => {
    const corner = frame.querySelector('.m3-spot-card')!.getBoundingClientRect();
    return [...frame.querySelectorAll('.m3-spot-card__actions .m3-btn')].map((button) => {
      const box = button.getBoundingClientRect();
      return { text: button.textContent!.trim(), left: Math.round(box.left - corner.left), top: Math.round(box.top - corner.top) };
    });
  });

  test('share a catch: the owner shares a public catch and the link opens signed out', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const { id, path } = await backdoor<{ id: number; path: string }>('shared_catch', {
      user_id: anglers.angler.id, fish_id: fish!.id, notes: `Notes ${run}`,
    });
    const angler = await signedInPage(browser, anglers.angler);
    const errors: string[] = [];
    angler.on('pageerror', (error) => { errors.push(error.message); });
    // No headless browser has a share sheet: this stands in for it, and keeps
    // what the page handed over.
    type SheetWindow = Window & { handedOver: { title: string; url: string }[]; said: string[]; dismiss?: boolean };
    await angler.addInitScript(() => {
      const page = window as unknown as SheetWindow;
      page.handedOver = [];
      page.said = []; // what the card says at the moment it asks for the sheet
      Object.defineProperty(Navigator.prototype, 'share', { configurable: true, value: (data: { title: string; url: string }) => {
        page.handedOver.push(data);
        page.said.push([...document.querySelectorAll('.m3-share__status')].map((status) => status.textContent).join(''));
        return page.dismiss ? Promise.reject(new DOMException('Share canceled', 'AbortError')) : Promise.resolve();
      } });
    });
    const handedOver = () => angler.evaluate(() => (window as unknown as SheetWindow).handedOver);

    for (const place of ['/catches', `/catches/${id}`]) {
      await angler.goto(place);
      const card = shareCard(angler, id);
      const button = shareButton(card, fish!.name);
      await expect(button).toBeVisible();
      // Nothing is wider than the screen, on a phone too.
      await expectFitsScreen(angler);
      await fontsReady(angler);
      const before = await buttonPlaces(card);
      expect(before).toHaveLength(3);

      // One tap: the sheet, and what the link shows.
      await button.click();
      const url = new URL(path, angler.url()).href;
      await expect.poll(handedOver).toEqual([{ title: `24 in ${fish!.name.toLowerCase()} on Spot2fish`, url }]);
      await expect(card.getByRole('status')).toHaveText(linkNote);
      expect(await buttonPlaces(card), 'the line moves no button').toEqual(before);
      await expectFitsScreen(angler);

      // Closing the sheet without choosing anything is not an error.
      await angler.evaluate(() => { (window as unknown as SheetWindow).dismiss = true; });
      await button.click();
      await expect.poll(async () => (await handedOver()).length).toBe(2);
      await expect(card.getByRole('status')).toHaveText(linkNote);
      expect(await buttonPlaces(card), 'a dismissed sheet moves no button').toEqual(before);
      await expect(card.getByRole('textbox')).toHaveCount(0);
      expect(await angler.evaluate(() => (window as unknown as SheetWindow).said)).toEqual([linkNote, linkNote]);
    }
    expect(errors).toEqual([]);

    const [{ url }] = await handedOver();
    const visitor = await (await newVisitor(browser)).newPage();
    expect((await visitor.goto(url))?.status()).toBe(200);
    await expect(visitor.getByRole('heading', { level: 1, name: fish!.name })).toBeVisible();
  });

  test('share a catch: copies the link where there is no share sheet', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const { id, path } = await backdoor<{ id: number; path: string }>('shared_catch', {
      user_id: anglers.angler.id, fish_id: fish!.id, notes: `Notes ${run}`,
    });
    const angler = await signedInPage(browser, anglers.angler);
    await angler.context().grantPermissions(['clipboard-read', 'clipboard-write']);
    await angler.addInitScript(() => {
      Object.defineProperty(Navigator.prototype, 'share', { configurable: true, value: undefined });
    });
    await angler.goto('/catches');
    const card = shareCard(angler, id);
    const link = new URL(path, angler.url()).href;
    await fontsReady(angler);
    const before = await buttonPlaces(card);
    expect(before).toHaveLength(3);

    await shareButton(card, fish!.name).click();
    await expect(card.getByRole('status')).toHaveText(`Link copied. ${linkNote}`);
    expect(await buttonPlaces(card), '"Link copied" moves no button').toEqual(before);
    expect(await angler.evaluate(() => navigator.clipboard.readText())).toBe(link);
    await expect(card.getByRole('textbox')).toHaveCount(0);

    // A browser that refuses the clipboard: the link itself, ready to copy.
    await angler.evaluate(() => {
      navigator.clipboard.writeText = () => Promise.reject(new DOMException('Write permission denied.', 'NotAllowedError'));
    });
    await shareButton(card, fish!.name).click();
    const field = card.getByRole('textbox', { name: 'Link to this catch' });
    await expect(field).toBeVisible();
    await expect(field).toBeFocused();
    expect(await buttonPlaces(card), 'the link field moves no button').toEqual(before);
    await expect(field).toHaveValue(link);
    await expect(field).not.toBeEditable();
    expect(await field.evaluate((input: HTMLInputElement) => input.value.slice(input.selectionStart ?? 0, input.selectionEnd ?? 0))).toBe(link);
    await expect(card.getByRole('status')).toHaveText(linkNote);
    await expectFitsScreen(angler);
  });

  test('share a catch: making it public adds Share, private removes it', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const seeded = { user_id: anglers.angler.id, fish_id: fish!.id };
    const { id } = await backdoor<{ id: number }>('shared_catch', { ...seeded, notes: `Edited ${run}` });
    const other = await backdoor<{ id: number }>('shared_catch', { ...seeded, notes: `Left alone ${run}` });
    const angler = await signedInPage(browser, anglers.angler);
    await angler.goto('/catches');
    await angler.evaluate(() => { (window as Window & { sameLoad?: boolean }).sameLoad = true; });
    const card = shareCard(angler, id);
    const button = shareButton(card, fish!.name);
    const otherButton = shareButton(shareCard(angler, other.id), fish!.name);

    // Edits the catch in its card, on the logbook itself.
    const setPublic = async (shared: boolean) => {
      await card.getByRole('link', { name: /edit/i }).click();
      const box = card.locator('md-checkbox[name="catch[public]"]');
      await expect(box).toHaveJSProperty('checked', !shared);
      await box.click();
      await expect(box).toHaveJSProperty('checked', shared);
      await submitForm(angler, card.locator('md-filled-button[type="submit"]'));
      await expect(card).toContainText(`Edited ${run}`);
    };

    await expect(button).toBeVisible();
    await setPublic(false);
    await expect(button).toHaveCount(0);
    await expect(otherButton).toBeVisible();

    await setPublic(true);
    await expect(button).toBeVisible();
    await expect(otherButton).toBeVisible();
    expect(await angler.evaluate(() => (window as Window & { sameLoad?: boolean }).sameLoad), 'no reload').toBe(true);

    // The same after a reload.
    await angler.reload();
    await expect(button).toBeVisible();
  });
});

// S2F-155: the trip Forecast card is short on a phone, styled with the
// Material tokens in both themes, and lists spots in the trip's own order.
test.describe('trip forecast card layout', () => {
  async function seriousForecastViolations(page: Page): Promise<string[]> {
    const results = await new AxeBuilder({ page }).include('.trip-forecast').analyze();
    return results.violations
      .filter((violation) => violation.impact === 'serious' || violation.impact === 'critical')
      .map((violation) => `${violation.id}: ${violation.nodes.map((node) => node.target.join(' ')).join(', ')}`);
  }

  test('trip forecast: a compact card with spots in trip order, readable on a phone', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'creator' }]);
    // Run-unique exact US positions (digits 1-4, so rounding never carries)
    // and a spot south of the equator, which the NWS stand-in answers
    // "outside coverage", as in the forecast journey above. 29/-82, not that
    // journey's 28/-81: a cached NWS answer for a shared position would hide
    // the call it asserts on.
    const digits = [...run.slice(-4)].map((digit) => (Number(digit) % 4) + 1);
    const lat = `29.${digits[0]}${digits[1]}`;
    const long = `-82.${digits[2]}${digits[3]}`;
    const zander = `Zander Bend ${run}`;
    const abbot = `Abbot Cove ${run}`;
    // Short and without the run id, so its line fits a phone in any font: the
    // creator is new each run and the backdoor finds spots among theirs only.
    const reef = 'Zephyr Reef';
    await backdoor('spot', { user_id: anglers.creator.id, name: zander, lat: `${lat}2345`, long: `${long}2345`,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    await backdoor('spot', { user_id: anglers.creator.id, name: abbot, lat: `${lat}3456`, long: `${long}3456`,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    await backdoor('spot', { user_id: anglers.creator.id, name: reef, lat: -33.86, long: 151.21,
      visibility: 'private_spot', city: 'Sydney', state: 'New South Wales' });
    // Added to the trip in an order that is not name order (Zander before Abbot).
    const trip = await backdoor<{ id: number }>('trip', { name: `Compact Forecast ${run}`,
      creator_id: anglers.creator.id, spots: [zander, abbot, reef], start_in_days: 0, end_in_days: 1 });

    const page = await signedInPage(browser, anglers.creator);
    await page.goto(`/trips/${trip.id}`);
    const card = page.locator('.trip-forecast');
    await expect(card.getByText('Forecast', { exact: true })).toBeVisible();
    await card.scrollIntoViewIfNeeded();
    const frame = card.locator('turbo-frame#trip_forecast[complete]');
    const spots = frame.locator('.trip-forecast__spot');
    await expect(spots).toHaveCount(3);
    await expectNoBrokenFrame(page);

    // Same order as the spot cards below: by name.
    const names = (await frame.locator('.trip-forecast__spot-name').allTextContents()).map((name) => name.trim());
    const titles = (await page.locator('turbo-frame#spots .m3-spot-card__title').allTextContents()).map((title) => title.trim());
    expect(names).toEqual([abbot, zander, reef]);
    expect(titles).toEqual(names);

    // The first spot is open; the second is a closed row; the third has no forecast.
    const [first, second, third] = [spots.nth(0), spots.nth(1), spots.nth(2)];
    await expect(first.locator('li.trip-forecast__period')).toHaveCount(4);
    await expect(first.locator('li.trip-forecast__period').first()).toBeVisible();
    await expect(second.locator('li.trip-forecast__period')).toHaveCount(4);
    for (const row of await second.locator('li.trip-forecast__period').all()) await expect(row).toBeHidden();
    await expect(third).toHaveText(new RegExp(`^\\s*${reef}\\s*Forecast unavailable\\s*$`));
    await expect(third.locator('details, summary, li')).toHaveCount(0);
    const reefName = await third.locator('.trip-forecast__spot-name').boundingBox();
    const reefNote = await third.locator('.trip-forecast__note').boundingBox();
    expect(Math.abs(reefName!.y + reefName!.height - (reefNote!.y + reefNote!.height)),
      'the unavailable note sits on the name\'s line').toBeLessThan(6);

    // Rows: no bullets; the period name and its details start on one line.
    expect(await frame.locator('.trip-forecast__periods').first()
      .evaluate((list) => getComputedStyle(list).listStyleType)).toBe('none');
    const when = await first.locator('.trip-forecast__when').first().boundingBox();
    const details = await first.locator('.trip-forecast__details').first().boundingBox();
    expect(Math.abs(when!.y - details!.y), 'details start on the period name\'s line').toBeLessThan(6);
    await expect(first.locator('li.trip-forecast__period').first()).toContainText(': 68°F · NW 10 to 15 mph, gusts to 25 mph');
    // Spot names are title rows (title-medium), not h6 headings.
    const nameStyle = await first.locator('.trip-forecast__spot-name').evaluate((name) => {
      const style = getComputedStyle(name);
      return { size: style.fontSize, weight: style.fontWeight };
    });
    expect(nameStyle).toEqual({ size: '16px', weight: '500' });
    await expect(card.locator('h6')).toHaveCount(0);
    await expect(frame.locator('.trip-forecast__source')).toHaveText('Forecast from the National Weather Service');

    // Short on a phone, with the first spot card in view below it.
    if (isMobile(testInfo)) {
      const box = await card.boundingBox();
      expect(box!.height, 'the filled Forecast card on a phone').toBeLessThanOrEqual(400);
      await card.evaluate((element) => element.scrollIntoView({ block: 'center' }));
      const viewport = page.viewportSize()!;
      const scrolled = await card.boundingBox();
      expect(scrolled!.y + scrolled!.height).toBeLessThanOrEqual(viewport.height);
      await expect(page.locator('turbo-frame#spots .m3-spot-card__title').first()).toBeInViewport({ ratio: 1 });
    }

    expect(await seriousForecastViolations(page), 'axe on the Forecast card, light theme').toEqual([]);

    // A closed spot opens on tap.
    await second.locator('summary.trip-forecast__summary').click();
    for (const row of await second.locator('li.trip-forecast__period').all()) await expect(row).toBeVisible();

    // Dark theme, as the app bar's toggle stores it.
    await page.context().addInitScript(() => localStorage.setItem('theme', 'dark'));
    await page.reload();
    expect(await page.evaluate(() => document.documentElement.dataset.theme)).toBe('dark');
    await card.scrollIntoViewIfNeeded();
    await expect(frame.locator('.trip-forecast__spot')).toHaveCount(3);
    expect(await seriousForecastViolations(page), 'axe on the Forecast card, dark theme').toEqual([]);
  });
});

// S2F-154 (personal_bests, I-121): a species ranks by weight once it has a
// weight-only catch, and a heavier fish of the same length names both
// measures. Its own block, so sibling cards editing the journeys above do not
// collide with it.
test.describe('personal bests mixed measures (S2F-154)', () => {
  // Logs a catch from the logbook's own form (the page stays put and the stream
  // updates the cards in place). Blank weight or length is left empty.
  const logFromLogbook = async (page: Page, species: string, sizes: { weight?: string; length?: string }) => {
    await page.getByRole('link', { name: /log a catch|log your first catch/i }).first().click();
    const picker = page.locator('.m3-combobox');
    await picker.locator('md-outlined-text-field').click();
    await picker.locator('md-outlined-text-field').pressSequentially(species);
    await picker.locator('[role="option"]').filter({ hasText: species }).click();
    await page.locator('.m3-catch-details__summary').click();
    if (sizes.weight) await typeInto(page, '#catch_weight', sizes.weight);
    if (sizes.length) await typeInto(page, '#catch_length', sizes.length);
    await submitForm(page, page.locator('form[action="/catches"] md-filled-button[type="submit"]'));
  };

  // Once `card` is on the page (the stream arrived), the newest snackbar (the
  // stream prepends it) is the save notice alone: no personal best line. The
  // snackbars remove themselves, so a later "not.toContainText" proves nothing.
  const expectPlainNotice = async (page: Page, card: Locator) => {
    await expect(card).toHaveCount(1);
    await expect(page.locator('#flash .m3-snackbar').first()).toHaveText(/^\s*Catch was successfully logged\.\s*$/);
  };

  // A card by the meta line it prints ("6.0 lb · 22.0 in", "5.0 lb", "— · 9.0 in").
  const cardBy = (page: Page, sizes: { weight?: string; length?: string }) => {
    const cards = page.locator('turbo-frame[id^="catch_"]');
    const w = sizes.weight ? `${sizes.weight}(\\.0)? lb` : '—';
    const text = sizes.length ? `${w} · ${sizes.length}(\\.0)? in\\b` : `${w}(?!\\s*·)`;
    return cards.filter({ hasText: new RegExp(text) });
  };

  test('personal bests: a heavier fish of the same length names both measures', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const angler = await signedInPage(browser, anglers.angler);
    const chip = (scope: Locator) => scope.getByLabel(`Personal best ${species}`);
    const cards = angler.locator('turbo-frame[id^="catch_"]');

    await navigate(angler, testInfo, '/catches');
    await logFromLogbook(angler, species, { length: '18' });
    await expectFlash(angler, 'Catch was successfully logged.');
    await logFromLogbook(angler, species, { weight: '6', length: '22' });
    await expectFlash(angler, 'Catch was successfully logged.');
    await expect(chip(cardBy(angler, { weight: '6', length: '22' }))).toBeVisible();

    // Same length, heavier: the line names length and weight of both catches.
    await logFromLogbook(angler, species, { weight: '7', length: '22' });
    await expectFlash(angler, new RegExp(
      `New personal best ${species}: 22 in, 7 lb \\(was 22 in, 6 lb, [A-Z][a-z]+ \\d{4}\\)\\.`));
    await expect(chip(cardBy(angler, { weight: '7', length: '22' }))).toBeVisible();
    await expect(chip(cardBy(angler, { weight: '6', length: '22' }))).toHaveCount(0);
    await expect(chip(cards)).toHaveCount(1);

    // Equal on both: still a tie, and the line names the length alone.
    await logFromLogbook(angler, species, { weight: '7', length: '22' });
    await expectFlash(angler, `Ties your personal best ${species}: 22 in.`);
    await expect(chip(cards)).toHaveCount(1);
  });

  test('personal bests: a length-only catch never takes the chip from a weight-only best', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const angler = await signedInPage(browser, anglers.angler);
    const chip = (scope: Locator) => scope.getByLabel(`Personal best ${species}`);
    const cards = angler.locator('turbo-frame[id^="catch_"]');

    await navigate(angler, testInfo, '/catches');
    await logFromLogbook(angler, species, { weight: '5' });
    await expectFlash(angler, 'Catch was successfully logged.');

    // A 9 in length-only catch: no line, and the chip goes to the 5 lb catch.
    await logFromLogbook(angler, species, { length: '9' });
    await expectPlainNotice(angler, cardBy(angler, { length: '9' }));
    await expect(chip(cardBy(angler, { weight: '5' }))).toBeVisible();
    await expect(chip(cardBy(angler, { length: '9' }))).toHaveCount(0);

    // However long.
    await logFromLogbook(angler, species, { length: '60' });
    await expectPlainNotice(angler, cardBy(angler, { length: '60' }));
    await expect(chip(cardBy(angler, { length: '60' }))).toHaveCount(0);

    await angler.reload();
    await expect(chip(cards)).toHaveCount(1);
    await expect(chip(cardBy(angler, { weight: '5' }))).toBeVisible();
  });
});

// S2F-201: bite mode with no signal. Each tap is kept on the phone first, then
// sent; the server logs a UUID once however often it is sent.
test.describe('bite mode offline (S2F-201)', () => {
  const HINT = 'Keep this page open. If the signal drops, your taps are saved on this phone. You need signal to open it.';
  const CANNOT_UNDO = "Can't undo a saved catch without signal. You can delete it from your logbook later.";
  const waitingFor = (count: number) => `Saved on this phone. ${count} waiting for signal.`;
  const status = (page: Page) => page.locator('.m3-bite-mode__waiting');
  const tally = (page: Page) => page.locator('#bite_tally');
  const buttons = (page: Page) => page.locator('.m3-bite-mode__species').getByRole('button');
  const undo = (page: Page) => page.getByRole('button', { name: /undo last/i });
  const stored = (page: Page) => page.evaluate(() => Object.keys(localStorage).filter((key) => key.startsWith('s2f:catch-queue:')).length);

  // An angler at one of their own spots, where each of `names` (the three
  // buttons) was caught once, yesterday.
  async function atTheWater(browser: Browser, testInfo: TestInfo, spotName?: string, species?: string[]) {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'angler' }]);
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: spotName ?? `No Bars ${run}`, lat: 28.4,
      long: -81.3, visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const names = await backdoor<string[]>('bite_history', { run, user_id: anglers.angler.id, spot_id: spot.id, count: 3, names: species });
    const page = await signedInPage(browser, anglers.angler);
    return { page, names, path: `/catches/bite?spot_id=${spot.id}`, spotId: spot.id, anglerId: anglers.angler.id, email: anglers.angler.email };
  }

  async function openBite(page: Page, path: string): Promise<void> {
    await page.goto(path);
    await expect(status(page)).toHaveText(HINT);
  }

  // The logbook's cards of one species, newest first, without the one planted.
  async function logged(page: Page, name: string): Promise<string[]> {
    await page.goto('/catches');
    const cards = page.locator('turbo-frame[id^="catch_"]').filter({ hasText: name });
    await expect(cards.first()).toBeVisible();
    const ids = await cards.evaluateAll((nodes) => nodes.map((node) => node.id.replace('catch_', '')));
    return ids.sort((a, b) => Number(b) - Number(a)).slice(0, -1);
  }

  test('bite mode offline: taps wait on the phone and each fish is logged once', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    // The phone's clock runs two hours behind the send, as if the signal had
    // been gone that long: the logbook must show the tap's time.
    const tapped = new Date(Date.now() - 2 * 3_600_000);
    await page.clock.install({ time: tapped });
    await openBite(page, path);

    await page.context().setOffline(true);
    for (const index of [0, 1, 2]) await buttons(page).nth(index).click();
    await page.clock.fastForward(3_500);
    await buttons(page).nth(0).click();
    await expect(status(page)).toHaveText(waitingFor(4));
    await expect(tally(page)).toContainText('No fish yet this session');

    await page.context().setOffline(false);
    await expect(status(page)).toHaveText('');
    await expect(tally(page)).toContainText(`2 ${names[0]}, 1 ${names[1]}, 1 ${names[2]} this session`);
    expect(await stored(page)).toBe(0);

    const counts = [];
    for (const name of names) {
      const ids = await logged(page, name);
      counts.push(ids.length);
      for (const id of ids) {
        await page.goto(`/catches/${id}/edit`);
        const caught = await page.locator('md-outlined-text-field[name="catch[caught_at]"]').evaluate((field) => (field as HTMLInputElement).value);
        const minutesAfterTap = (Date.parse(`${caught}Z`) - tapped.getTime()) / 60_000;
        expect(minutesAfterTap).toBeGreaterThan(-1.1);
        expect(minutesAfterTap).toBeLessThan(5);
        await expect(page.locator('md-checkbox[name="catch[public]"]')).toHaveJSProperty('checked', false);
      }
    }
    expect(counts).toEqual([2, 1, 1]);
  });

  test('bite mode offline: a lost reply and two tabs still log one fish', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    const context = page.context();
    await openBite(page, path);

    // The server saves the fish; the reply never reaches the phone.
    let reached = 0;
    await context.route('**/catches/bite', async (route) => {
      if (route.request().method() !== 'POST') return route.fallback();
      const answer = await route.fetch();
      if (answer.ok()) reached += 1;
      return route.abort('connectionreset');
    });
    await buttons(page).nth(0).click();
    await expect(status(page)).toHaveText(waitingFor(1));
    expect(reached).toBeGreaterThan(0);
    await page.close();

    // Closed before it was confirmed, then opened again, twice at once.
    await context.unroute('**/catches/bite');
    const answers: string[] = [];
    context.on('response', async (response) => {
      if (response.request().method() !== 'POST' || !response.url().endsWith('/catches/bite')) return;
      answers.push(((await response.json()) as { result: string }).result);
    });
    const tabs = [await context.newPage(), await context.newPage()];
    await Promise.all(tabs.map((tab) => tab.goto(path)));
    for (const tab of tabs) await expect.poll(() => stored(tab)).toBe(0);
    await expect.poll(() => answers.length).toBeGreaterThan(0);
    expect(new Set(answers)).toEqual(new Set(['already_saved']));

    expect(await logged(tabs[0], names[0])).toHaveLength(1);
  });

  test('bite mode offline: a double tap is one fish', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    await openBite(page, path);

    // With signal: one species twice, then another right away.
    await buttons(page).nth(0).dblclick();
    await buttons(page).nth(1).click();
    await expect(tally(page)).toContainText(`1 ${names[0]}, 1 ${names[1]} this session`);

    // Without.
    await page.context().setOffline(true);
    await buttons(page).nth(2).dblclick();
    await expect(status(page)).toHaveText(waitingFor(1));
    await page.context().setOffline(false);
    await expect(tally(page)).toContainText(`1 ${names[0]}, 1 ${names[1]}, 1 ${names[2]} this session`);

    for (const name of names) expect(await logged(page, name)).toHaveLength(1);
  });

  test('bite mode offline: undo takes back a waiting fish, then a saved one', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    await openBite(page, path);
    await expect(undo(page)).toBeDisabled();
    await buttons(page).nth(0).click();
    await expect(tally(page)).toContainText(`1 ${names[0]} this session`);

    // The second fish reaches the server, but the phone cannot know.
    let reached = 0;
    await page.route('**/catches/bite', async (route) => {
      if ((await route.fetch()).ok()) reached += 1;
      await route.abort('connectionreset');
    });
    await buttons(page).nth(1).click();
    await expect(status(page)).toHaveText(waitingFor(1));
    expect(reached).toBeGreaterThan(0);

    // Undone with no signal: it leaves the count now, the server later.
    await page.context().setOffline(true);
    await undo(page).click();
    await expect(status(page)).not.toContainText('waiting');

    // What is left is saved, and that needs signal.
    await undo(page).click();
    await expect(status(page)).toHaveText(CANNOT_UNDO);
    await expect(tally(page)).toContainText(`1 ${names[0]} this session`);

    await page.unroute('**/catches/bite');
    await page.context().setOffline(false);
    await expect.poll(() => stored(page)).toBe(0);
    await expect(tally(page)).toContainText(`1 ${names[0]} this session`);
    expect(await logged(page, names[1])).toHaveLength(0);
    expect(await logged(page, names[0])).toHaveLength(1);

    // With signal, Undo takes the saved one back.
    await page.goto(path);
    await buttons(page).nth(0).click();
    await expect(tally(page)).toContainText(`1 ${names[0]} this session`);
    await undo(page).click();
    await expect(tally(page)).toContainText('Removed the last catch.');
    await expect(undo(page)).toBeDisabled();
    expect(await logged(page, names[0])).toHaveLength(1);
  });

  test('bite mode offline: a fish another tab sent is counted here, and undo takes that one back', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    await openBite(page, path);
    // Only this tab has no way to send; the logbook in the other one does.
    const cannotSend = () => page.route('**/catches/bite', (route) => route.abort('connectionreset'));
    const elsewhere = await page.context().newPage();
    const otherTabSends = async () => {
      await elsewhere.goto('/catches');
      await expect.poll(() => stored(elsewhere)).toBe(0);
    };

    // The first fish: the tally catches up without another tap.
    await cannotSend();
    await buttons(page).nth(0).click();
    await expect(status(page)).toHaveText(waitingFor(1));
    await otherTabSends();
    await expect(status(page)).toHaveText('');
    await expect(tally(page)).toContainText(`1 ${names[0]} this session`);
    await expect(undo(page)).toBeEnabled();

    // One saved here, then one more sent there: that one is the newest.
    await page.unroute('**/catches/bite');
    await buttons(page).nth(1).click();
    await expect(tally(page)).toContainText(`1 ${names[1]}`);
    await cannotSend();
    await buttons(page).nth(2).click();
    await expect(status(page)).toHaveText(waitingFor(1));
    await otherTabSends();
    await expect(tally(page)).toContainText(`1 ${names[2]}`);
    await undo(page).click();
    await expect(tally(page)).toContainText('Removed the last catch.');

    expect(await logged(page, names[2])).toHaveLength(0);
    for (const name of [names[0], names[1]]) expect(await logged(page, name)).toHaveLength(1);
  });

  // Independent checks (QA). A phone that gets every wrong answer there is, is
  // reloaded in between, and has a second tab sending as well.
  test('bite mode offline: bad answers, reloads and a second tab lose no fish and log none twice', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    const context = page.context();
    await page.clock.install();
    await openBite(page, path);

    // Each answer in turn, then again: saved but the reply is lost, saved but
    // answered by something that is not the app, never sent at all.
    let sent = 0;
    const html = { status: 200, contentType: 'text/html', body: '<h1>Sign in to the campground Wi-Fi</h1>' };
    await context.route('**/catches/bite', async (route) => {
      if (route.request().method() !== 'POST') return route.fallback();
      switch (sent++ % 6) {
        case 0: await route.fetch(); return route.abort('connectionreset');
        case 1: return route.fulfill({ status: 503, body: 'down' });
        case 2: await route.fetch(); return route.fulfill(html);
        case 3: return route.fulfill({ status: 302, headers: { Location: '/users/sign_in' } });
        case 4: return route.fulfill({ status: 200, json: { client_uuid: '00000000-0000-4000-8000-000000000000', result: 'saved' } });
        default: return route.abort('internetdisconnected');
      }
    });

    // One of the answers is a redirect to sign-in, which the line may say (S2F-202).
    const eitherLine = (count: number) => new RegExp(`^(Saved on this phone\\. ${count} waiting for signal|${count} waiting\\. Sign in again to send them)\\.$`);
    for (const index of [0, 1, 2]) await buttons(page).nth(index).click();
    await expect(status(page)).toHaveText(eitherLine(3));
    await page.clock.fastForward(4_000);
    await context.setOffline(true);
    for (const index of [0, 1]) await buttons(page).nth(index).click();
    await expect(status(page)).toHaveText(waitingFor(5));
    await context.setOffline(false);
    // A lost answer ends the round, so the signal comes back until each of the
    // six has been given.
    await expect.poll(async () => {
      await page.evaluate(() => window.dispatchEvent(new Event('online')));
      return sent;
    }).toBeGreaterThan(6);

    // Past the two seconds in which a new tap is not yet counted as waiting: a
    // reload inside them can show too low a count (QA finding on the card).
    await page.clock.fastForward(3_000);
    await page.reload();
    await expect(status(page)).toHaveText(eitherLine(5));
    expect(await stored(page)).toBe(5);

    // The signal is good again, for two tabs at the same moment.
    await context.unroute('**/catches/bite');
    const other = await context.newPage();
    await Promise.all([page.reload(), other.goto('/catches')]);
    await expect.poll(() => stored(page)).toBe(0);
    await expect(status(page)).not.toContainText('waiting');
    expect(await logged(other, names[0])).toHaveLength(2);
    expect(await logged(other, names[1])).toHaveLength(2);
    expect(await logged(other, names[2])).toHaveLength(1);
  });

  test('bite mode offline: a fish waits through an expired session and another angler signing in', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { page, names, path } = await atTheWater(browser, testInfo);
    const { anglers } = await seedAnglers(`${run}9`, [{ key: 'other' }]);
    const context = page.context();
    await openBite(page, path);
    const mine = await context.cookies();

    await context.clearCookies();
    await buttons(page).nth(0).click();
    await expect(status(page)).toHaveText('1 waiting. Sign in again to send them.');

    // Somebody else on the same phone: nothing of it is theirs, and the page
    // left open by the first angler saves nothing into their logbook.
    const posts: string[] = [];
    context.on('request', (request) => {
      if (request.method() === 'POST' && request.url().endsWith('/catches/bite')) posts.push(request.url());
    });
    const theirs = await context.newPage();
    await signIn(theirs, anglers.other.email);
    await theirs.goto('/catches');
    await expect(theirs.locator('turbo-frame[id^="catch_"]')).toHaveCount(0);
    expect(posts).toEqual([]);
    const refused = page.waitForResponse((response) => response.url().endsWith('/catches/bite'));
    await buttons(page).nth(1).click();
    expect((await refused).ok()).toBe(false);
    await expect(status(page)).toHaveText('2 waiting. Reload this page to send them. You may need to sign in again.');
    await theirs.goto('/catches');
    await expect(theirs.locator('turbo-frame[id^="catch_"]')).toHaveCount(0);
    expect(await stored(theirs)).toBe(2);

    // The first angler is back.
    await context.clearCookies();
    await context.addCookies(mine);
    await theirs.goto('/catches');
    await expect.poll(() => stored(theirs)).toBe(0);
    for (const name of [names[0], names[1]]) expect(await logged(theirs, name)).toHaveLength(1);
  });

  test('bite mode offline: undo while the fish is being sent, and undo from another tab', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    const context = page.context();
    await openBite(page, path);

    // The server has saved it; the answer is still on its way when Undo is pressed.
    let release = () => {};
    const held = new Promise<void>((resolve) => { release = resolve; });
    let saved = false;
    await context.route('**/catches/bite', async (route) => {
      if (route.request().method() !== 'POST') return route.fallback();
      const response = await route.fetch();
      saved = response.ok();
      await held;
      return route.fulfill({ response });
    });
    await buttons(page).nth(0).click();
    await expect.poll(() => saved).toBe(true);
    await undo(page).click();
    release();
    await expect.poll(() => stored(page)).toBe(0);
    await expect(tally(page)).toContainText('No fish yet this session');
    await context.unroute('**/catches/bite');

    // Kept with no signal here, undone in a second tab of the same session.
    await context.setOffline(true);
    await buttons(page).nth(1).click();
    await expect(status(page)).toHaveText(waitingFor(1));
    await context.route('**/catches/bite', (route) => (route.request().method() === 'POST' ? route.abort('connectionreset') : route.fallback()));
    await context.setOffline(false);
    const second = await context.newPage();
    const since = await page.locator('.m3-bite-mode').getAttribute('data-offline-bite-since-value');
    await second.goto(`${path}&since=${since}`);
    await expect(status(second)).toHaveText(waitingFor(1));
    await context.unroute('**/catches/bite');
    await undo(second).click();
    await expect.poll(() => stored(second)).toBe(0);
    await expect(status(page)).not.toContainText('waiting');

    expect(await logged(second, names[0])).toHaveLength(0);
    expect(await logged(second, names[1])).toHaveLength(0);
  });

  test('bite mode offline: the species buttons never move', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    for (const width of [360, 412]) {
      await page.setViewportSize({ width, height: 800 });
      await openBite(page, path);
      await fontsReady(page);
      const top = () => buttons(page).first().evaluate((button) => button.getBoundingClientRect().top + window.scrollY);
      const start = await top();

      await buttons(page).nth(0).click();
      await expect(tally(page)).toContainText(`Logged ${names[0]}.`);
      expect(await top(), `after the first tap at ${width}`).toBe(start);

      await page.context().setOffline(true);
      await buttons(page).nth(1).click();
      await buttons(page).nth(2).click();
      await expect(status(page)).toHaveText(waitingFor(2));
      expect(await top(), `with taps waiting at ${width}`).toBe(start);

      await page.context().setOffline(false);
      await expect(tally(page)).toContainText(`1 ${names[2]} this session`);
      await expect(status(page)).toHaveText('');
      expect(await top(), `after the send at ${width}`).toBe(start);
    }
  });

  // Tapped, reloaded at once, and the first answer is an error: the others are
  // too young to count as waiting when the page draws its line.
  test('bite mode offline: every waiting fish is counted after a quick reload', async ({ browser }, testInfo) => {
    const { page, path } = await atTheWater(browser, testInfo);
    await openBite(page, path);
    await page.route('**/catches/bite', (route) => (route.request().method() === 'POST'
      ? route.fulfill({ status: 503, contentType: 'text/plain', body: 'busy' }) : route.fallback()));
    await page.context().setOffline(true);
    for (const index of [0, 1, 2]) await buttons(page).nth(index).click();
    await page.context().setOffline(false);
    await page.reload();
    expect(await stored(page)).toBe(3);
    await expect(status(page)).toHaveText(waitingFor(3));
  });

  // The share of a button that a finger at the top of the page can hit: what is
  // neither off the screen nor under something fixed (Mark Spot, the bottom bar).
  // What shows at its round corners is what it lies on, so those are not covered.
  const tappable = (button: Locator) => button.evaluate((node) => {
    const { left, top, width, height } = node.getBoundingClientRect();
    const steps = [...Array(20).keys()].map((step) => (step + 0.5) / 20);
    const hits = steps.flatMap((x) => steps.map((y) => document.elementFromPoint(left + x * width, top + y * height)));
    return hits.filter((hit) => hit && (node.contains(hit) || hit.contains(node))).length / hits.length;
  });

  // The boxes above the buttons whose text does not show in full: a word lies
  // outside its box or outside the tally. Text only for screen readers is not
  // looked at.
  const cutOff = (page: Page) => page.locator('.m3-bite-mode__waiting, .m3-bite-mode__line, .m3-bite-mode__summary')
    .evaluateAll((boxes) => boxes.filter((box) => {
      const frames = [box, box.closest('#bite_tally') ?? box].map((frame) => frame.getBoundingClientRect());
      const texts = document.createTreeWalker(box, NodeFilter.SHOW_TEXT);
      while (texts.nextNode()) {
        if (texts.currentNode.parentElement?.closest('.visually-hidden') || !texts.currentNode.textContent?.trim()) continue;
        const words = document.createRange();
        words.selectNodeContents(texts.currentNode);
        const outside = [...words.getClientRects()].some((word) => frames.some((frame) => word.bottom > frame.bottom + 1
          || word.top < frame.top - 1 || word.right > frame.right + 1));
        if (outside) return true;
      }
      return false;
    }).map((box) => box.textContent?.trim()));

  test('bite mode offline: nothing covers a species button on a small phone', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo, 'No Bars'); // one line, as most names are
    for (const [width, height] of [[360, 640], [360, 740], [360, 780], [390, 664], [393, 727], [412, 839]]) {
      await page.setViewportSize({ width, height });
      await openBite(page, path);
      await fontsReady(page);
      const allClear = async (when: string) => {
        await page.evaluate(() => window.scrollTo(0, 0));
        // The room above the buttons is small, and still shows its text in full
        // (a phone's; a desktop scrollbar takes 15 px of the width).
        if (isMobile(testInfo)) expect.soft(await cutOff(page), `text cut off at ${width}x${height}, ${when}`).toEqual([]);
        for (const index of [0, 1, 2]) {
          expect.soft(await tappable(buttons(page).nth(index)), `button ${index + 1} at ${width}x${height}, ${when}`).toBe(1);
        }
      };
      await allClear('before any tap');

      await buttons(page).nth(0).click();
      await expect(tally(page)).toContainText(`Logged ${names[0]}.`);
      await allClear('after a tap');

      await page.context().setOffline(true);
      await buttons(page).nth(1).click();
      await expect(status(page)).toHaveText(waitingFor(1));
      await allClear('with a tap waiting');
      await page.context().setOffline(false);
      await expect(status(page)).toHaveText('');
    }
    await expect(page.locator('.m3-fab--mark-spot')).toHaveCount(0);
  });

  // Two lines push the buttons down. On the smallest phone the bottom bar then
  // covers part of the third, no more than it did before this queue (75% clear).
  test('bite mode offline: a two-line spot name still leaves the buttons on a small phone', async ({ browser }, testInfo) => {
    const { page, path } = await atTheWater(browser, testInfo, 'The long sandbar behind the old pier');
    for (const [width, height, third] of [[360, 640, 0.74], [390, 664, 1]]) {
      await page.setViewportSize({ width, height });
      await openBite(page, path);
      await fontsReady(page);
      expect(await tappable(buttons(page).nth(0)), `button 1 at ${width}x${height}`).toBe(1);
      expect(await tappable(buttons(page).nth(1)), `button 2 at ${width}x${height}`).toBe(1);
      expect(await tappable(buttons(page).nth(2)), `button 3 at ${width}x${height}`).toBeGreaterThanOrEqual(third);
    }
  });

  // What the counts show, without the full list kept for screen readers.
  const counts = (page: Page) => page.locator('.m3-bite-mode__summary').evaluate((summary) => {
    const copy = summary.cloneNode(true) as HTMLElement;
    copy.querySelectorAll('.visually-hidden').forEach((node) => node.remove());
    return copy.textContent?.trim();
  });

  test('bite mode offline: the counts are never cut off without saying so', async ({ browser }, testInfo) => {
    // Long names of the real list, in the order of the buttons.
    const species = ['Greater Amberjack', 'Largemouth Bass', 'Lingcod', 'Spanish Mackerel', 'Spotted Seatrout',
      'White Sturgeon', 'Yellowtail Snapper'];
    const { page, path } = await atTheWater(browser, testInfo, 'No Bars', species);
    await page.clock.install();
    await openBite(page, path);
    await fontsReady(page);
    const showsInFull = async (when: string) => {
      for (const [width, height] of [[360, 640], [390, 664], [393, 727], [412, 839]]) {
        await page.setViewportSize({ width, height });
        await page.evaluate(() => window.scrollTo(0, 0));
        if (isMobile(testInfo)) expect.soft(await cutOff(page), `text cut off at ${width}, ${when}`).toEqual([]);
        for (const index of [0, 1, 2]) {
          expect.soft(await tappable(buttons(page).nth(index)), `button ${index + 1} at ${width}x${height}, ${when}`).toBe(1);
        }
      }
    };

    for (const index of [2, 0, 1]) await buttons(page).nth(index).click();
    await page.clock.fastForward(3_500);
    await buttons(page).nth(2).click();
    await expect(tally(page)).toContainText('2 Lingcod, 1 Greater Amberjack, 1 Largemouth Bass this session');
    await expect(tally(page)).toContainText('Logged Lingcod.');
    expect(await counts(page)).toBe('2 Lingcod, 1 Greater Amberjack, 1 Largemouth Bass this session');
    await showsInFull('three species');

    // More than fits: the total, the first ones and how many fish more, which
    // add up. Screen readers still get every species.
    await page.locator('.m3-bite-mode__other summary').click();
    for (const name of species.slice(3)) {
      await page.locator('#bite_mode_fish_id').selectOption({ label: name });
      await page.locator('.m3-bite-mode__other-form').getByRole('button', { name: 'Log' }).click();
      await expect(tally(page)).toContainText(`Logged ${name}.`);
    }
    expect(await counts(page)).toBe('8 fish: 2 Lingcod, 1 Greater Amberjack, +5 more');
    await expect(page.locator('.m3-bite-mode__summary')).toContainText(`2 Lingcod, ${species.filter((name) => name !== 'Lingcod')
      .map((name) => `1 ${name}`).join(', ')} this session`);
    await showsInFull('seven species');
  });

  // S2F-202: what is still on the phone, why, and what happens to it when the
  // angler leaves. The card is empty until offline_waiting_controller.js fills it.
  const card = (page: Page) => page.locator('[data-controller~="offline-waiting"]');
  const cardTitle = (page: Page) => card(page).locator('[data-offline-waiting-target="title"]');
  const waitingRows = (page: Page) => card(page).getByRole('listitem');
  const inLogbook = (page: Page, name: string) => page.locator('turbo-frame[id^="catch_"]').filter({ hasText: name });

  // A phone whose taps do not reach the server, in every tab, until `release`.
  async function holdTaps(page: Page): Promise<() => Promise<void>> {
    await page.context().route('**/catches/bite', (route) => (route.request().method() === 'POST'
      ? route.abort('connectionreset') : route.fallback()));
    return () => page.context().unroute('**/catches/bite');
  }

  async function tapWaiting(page: Page, path: string, indexes: number[]): Promise<void> {
    await openBite(page, path);
    for (const index of indexes) await buttons(page).nth(index).click();
    await expect(status(page)).toHaveText(waitingFor(indexes.length));
  }

  test('waiting catches: the logbook lists them until they are sent', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    await page.goto('/catches');
    await expect(inLogbook(page, names[0])).toHaveCount(1);
    await expect(card(page)).toBeHidden();

    const release = await holdTaps(page);
    await tapWaiting(page, path, [0, 1]);
    await page.goto('/catches');
    await expect(cardTitle(page)).toHaveText('2 catches waiting');
    await expect(waitingRows(page)).toHaveCount(2);
    for (const index of [0, 1]) {
      await expect(waitingRows(page).nth(index)).toContainText(names[index]);
      await expect(waitingRows(page).nth(index)).toContainText(/\d{1,2}:\d{2}/);
    }
    await expect(inLogbook(page, names[0])).toHaveCount(1);
    await expectFitsScreen(page);
    expect((await new AxeBuilder({ page }).include('[data-controller~="offline-waiting"]').analyze()).violations).toEqual([]);

    // The signal is back: they leave the card, and Refresh shows them in the log.
    await release();
    await page.evaluate(() => window.dispatchEvent(new Event('online')));
    await expect(cardTitle(page)).toHaveText('2 sent');
    await expect(waitingRows(page)).toHaveCount(0);
    await card(page).getByRole('link', { name: 'Refresh' }).click();
    for (const name of [names[0], names[1]]) await expect(inLogbook(page, name)).toHaveCount(2);
    await expect(card(page)).toBeHidden();
    expect(await stored(page)).toBe(0);
  });

  test('waiting catches: an expired session keeps them until the angler signs in again', async ({ browser }, testInfo) => {
    const { page, names, path, email } = await atTheWater(browser, testInfo);
    const logbook = await page.context().newPage();
    await logbook.goto('/catches');
    await openBite(page, path);

    await page.context().clearCookies();
    await buttons(page).nth(0).click();
    await expect(status(page)).toHaveText('1 waiting. Sign in again to send them.');
    await expect(card(logbook)).toContainText('Sign in again to send them.');
    await buttons(page).nth(1).click();
    await expect(status(page)).toHaveText('2 waiting. Sign in again to send them.');

    // The signed-out page cannot know whose phone it is.
    await logbook.goto('/users/sign_in');
    await expect(logbook.getByText(/waiting/)).toHaveCount(0);
    expect(await stored(logbook)).toBe(2);

    await signIn(logbook, email);
    await expect.poll(() => stored(logbook)).toBe(0);
    for (const name of [names[0], names[1]]) expect(await logged(logbook, name)).toHaveLength(1);
  });

  test('waiting catches: a spot that is gone doesn\'t block the rest', async ({ browser }, testInfo) => {
    const { page, names, path, spotId, anglerId } = await atTheWater(browser, testInfo);
    const other = await backdoor<{ id: number }>('spot', { user_id: anglerId, name: `Second Pier ${runId(testInfo)}`, lat: 28.6,
      long: -81.5, visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const release = await holdTaps(page);
    await tapWaiting(page, path, [0]);
    await page.goto(`/catches/bite?spot_id=${other.id}`);
    await expect(status(page)).toHaveText(waitingFor(1));
    await page.getByRole('button', { name: names[1] }).click();
    await expect(status(page)).toHaveText(waitingFor(2));

    await page.goto(`/spots/${spotId}/edit`);
    await answerDeleteConfirm(page, page.getByRole('link', { name: /delete .* fishing spot/i }), 'accept');
    await expectFlash(page, 'Spot was successfully destroyed.');
    await release();

    await page.goto(`/catches/bite?spot_id=${other.id}`);
    await expect(status(page)).toHaveText("1 couldn't send: that spot isn't yours any more. See your logbook.");
    await expect.poll(() => stored(page)).toBe(1); // the other one was sent
    await page.goto('/catches');
    await expect(cardTitle(page)).toHaveText("1 couldn't send");
    await expect(waitingRows(page)).toContainText(names[0]);
    await expect(waitingRows(page)).toContainText("Couldn't send: that spot isn't yours any more.");
    await expect(card(page)).not.toContainText('No Bars');
    expect((await new AxeBuilder({ page }).include('[data-controller~="offline-waiting"]').analyze()).violations).toEqual([]);
    await expect(inLogbook(page, names[1])).toHaveCount(2);
    await expectFitsScreen(page);

    const remove = waitingRows(page).getByRole('button', { name: 'Remove' });
    expect(await answerDeleteConfirm(page, remove, 'dismiss')).toBe("Remove this catch from this phone? It isn't in your logbook.");
    await expect(waitingRows(page)).toHaveCount(1);
    await answerDeleteConfirm(page, remove, 'accept');
    await expect(card(page)).toHaveCount(0);
    expect(await stored(page)).toBe(0);
  });

  test('waiting catches: signing out warns first and then clears them', async ({ browser }, testInfo) => {
    const { page, path } = await atTheWater(browser, testInfo);
    await holdTaps(page);
    await tapWaiting(page, path, [0, 1]);
    const question = "2 catches haven't been sent yet. Sign out and lose them?";
    await page.goto('/menu');
    const signOut = page.getByRole('button', { name: /sign out/i });

    expect(await answerDeleteConfirm(page, signOut, 'dismiss')).toBe(question);
    await expect(signOut).toBeEnabled();
    expect(await stored(page)).toBe(2);
    await page.goto('/menu');
    await expect(signOut).toBeVisible();
    expect(await stored(page)).toBe(2);

    // Accepted, but there is no signal to sign out with: nothing is lost.
    await page.context().setOffline(true);
    const failed = page.waitForEvent('requestfailed', (request) => request.url().endsWith('/users/sign_out'));
    expect(await answerDeleteConfirm(page, signOut, 'accept')).toBe(question);
    await failed;
    await page.context().setOffline(false);
    await page.goto('/users/edit');
    expect(await stored(page)).toBe(2);

    expect(await answerDeleteConfirm(page, signOut, 'accept')).toBe(question);
    await expectFlash(page, 'Signed out successfully.');
    await expect.poll(() => stored(page)).toBe(0);
  });

  test('waiting catches: deleting the account clears them without a second question', async ({ browser }, testInfo) => {
    const { page, path } = await atTheWater(browser, testInfo);
    await holdTaps(page);
    await tapWaiting(page, path, [0]);
    await page.goto('/users/edit');
    const questions: string[] = [];
    page.on('dialog', async (dialog) => { questions.push(dialog.message()); await dialog.accept(); });
    await page.getByRole('button', { name: /Delete Account/ }).click();
    await expectFlash(page, 'Bye! Your account has been successfully cancelled.');
    expect(questions).toHaveLength(1);
    expect(questions[0]).toMatch(/^Permanently delete your account\?/);
    await expect.poll(() => stored(page)).toBe(0);
  });

  test('waiting catches: an account deletion that an expired session refused keeps them', async ({ browser }, testInfo) => {
    const { page, names, path, email } = await atTheWater(browser, testInfo);
    const release = await holdTaps(page);
    await tapWaiting(page, path, [0]);
    await page.goto('/users/edit');
    await page.context().clearCookies();
    await answerDeleteConfirm(page, page.getByRole('button', { name: /Delete Account/ }), 'accept');
    await expect(page).toHaveURL(/\/users\/sign_in$/);
    expect(await stored(page)).toBe(1);

    await release();
    await signIn(page, email);
    await expect.poll(() => stored(page)).toBe(0);
    expect(await logged(page, names[0])).toHaveLength(1);
  });

  // The same stale page as below, for a deletion: it lands on the feed, where
  // anglers write what they like, the marker of a real deletion included.
  test('waiting catches: a post cannot pass for a deleted account', async ({ browser }, testInfo) => {
    const { page, path, email, anglerId } = await atTheWater(browser, testInfo);
    const text = '<div role="status" data-account-deleted>Bye!</div>';
    await backdoor('post', { user_id: anglerId, body: text });
    await holdTaps(page);
    await tapWaiting(page, path, [0]);
    await page.goto('/users/edit');
    await page.context().clearCookies();
    const other = await page.context().newPage();
    await signIn(other, email);

    await answerDeleteConfirm(page, page.getByRole('button', { name: /Delete Account/ }), 'accept');
    await expect(page).toHaveURL(/\/feed$/);
    await expect(page.getByText(text).first()).toBeVisible();
    expect(await stored(page)).toBe(1);
    await page.goto('/catches');
    await expect(cardTitle(page)).toHaveText('1 catch waiting');
  });

  // The menu was opened in a session that is over; the angler has signed in
  // again in another tab. The server refuses the old form and the angler is
  // still signed in, though Turbo reports a success.
  test('waiting catches: signing out from a stale page keeps them', async ({ browser }, testInfo) => {
    const { page, path, email } = await atTheWater(browser, testInfo);
    await holdTaps(page);
    await tapWaiting(page, path, [0]);
    await page.goto('/menu');
    await page.context().clearCookies();
    const other = await page.context().newPage();
    await signIn(other, email);

    await answerDeleteConfirm(page, page.getByRole('button', { name: /sign out/i }), 'accept');
    await expect(page).toHaveURL(/\/feed$/);
    expect(await stored(page)).toBe(1);
    await page.goto('/catches');
    await expect(cardTitle(page)).toHaveText('1 catch waiting');
  });

  test('waiting catches: one from more than 7 days ago is not sent, says so, and can be logged by hand and removed', async ({ browser }, testInfo) => {
    const { page, names, path } = await atTheWater(browser, testInfo);
    const caught = new Date(Date.now() - 8 * 24 * 3_600_000);
    await page.clock.install({ time: caught });
    await openBite(page, path);
    await page.context().setOffline(true);
    await buttons(page).nth(0).click();
    await expect(status(page)).toHaveText(waitingFor(1));
    await page.context().setOffline(false);
    await expect(status(page)).toHaveText("1 couldn't send: caught more than 7 days ago. See your logbook.");

    await page.goto('/catches');
    await expect(cardTitle(page)).toHaveText("1 couldn't send");
    const row = waitingRows(page);
    await expect(row).toContainText(names[0]);
    await expect(row).toContainText("Couldn't send: caught more than 7 days ago. Log it by hand, then remove it here");
    const [day, time] = await page.evaluate((at) => [new Date(at).toLocaleDateString([], { dateStyle: 'medium' }),
      new Date(at).toLocaleTimeString([], { hour: 'numeric' }).split(/\D/)[0]], caught.getTime());
    await expect(row).toContainText(new RegExp(`${day}, ${time}:\\d{2}`));
    await expect(inLogbook(page, names[0])).toHaveCount(1); // the one planted

    await row.getByRole('link', { name: 'Log it by hand' }).click();
    await expect(page).toHaveURL(/\/catches\/new$/);
    await page.goto('/catches');
    await answerDeleteConfirm(page, row.getByRole('button', { name: 'Remove' }), 'accept');
    await expect(card(page)).toHaveCount(0);
    expect(await stored(page)).toBe(0);
  });

  test('waiting catches: a second angler on the phone never sees or sends them', async ({ browser }, testInfo) => {
    const { anglers } = await seedAnglers(`${runId(testInfo)}9`, [{ key: 'other' }]);
    const { page, names, path } = await atTheWater(browser, testInfo);
    const context = page.context();
    const release = await holdTaps(page);
    await tapWaiting(page, path, [0]);

    // The first angler's session ends; their tab stays open.
    await context.clearCookies();
    const theirs = await context.newPage();
    await signIn(theirs, anglers.other.email);
    await release();
    const bodies: string[] = [];
    theirs.on('request', (request) => { if (request.url().endsWith('/catches/bite')) bodies.push(request.url()); });
    await theirs.goto('/catches');
    await expect(theirs.locator('#catches')).toBeAttached();
    await expect(card(theirs)).toBeHidden();
    await expect(theirs.getByText(names[0])).toHaveCount(0);

    // Taps in the open tab go nowhere, and it says so.
    await buttons(page).nth(1).click();
    await expect(status(page)).toHaveText('2 waiting. Reload this page to send them. You may need to sign in again.');
    await theirs.goto('/catches');
    await expect(theirs.locator('turbo-frame[id^="catch_"]')).toHaveCount(0);
    await expect(card(theirs)).toBeHidden();
    // Nor are they asked about when the second angler signs out.
    await theirs.goto('/menu');
    await theirs.getByRole('button', { name: /sign out/i }).click();
    await expectFlash(theirs, 'Signed out successfully.');
    expect(bodies).toEqual([]);
    expect(await stored(theirs)).toBe(2);
  });

  test('waiting catches: every line of the waiting area fits, and the buttons stay put', async ({ browser }, testInfo) => {
    const { page, path } = await atTheWater(browser, testInfo, 'No Bars');
    const lines: [string, string[]][] = [
      ['12 waiting. Reload this page to send them. You may need to sign in again.', Array(12).fill('stale_token')],
      ["1 waiting. 12 couldn't send: the size, bait or time wasn't accepted. See your logbook.", ['http_500', ...Array(12).fill('invalid')]],
      ["12 waiting. Your account is under review. 1 couldn't send: see your logbook.", [...Array(12).fill('suspended'), 'invalid']],
      ["12 waiting. Reload this page to send them. 1 couldn't send: see your logbook.", [...Array(12).fill('stale_token'), 'too_old']],
    ];
    for (const [width, height] of [[360, 640], [412, 839]]) {
      await page.setViewportSize({ width, height });
      await openBite(page, path);
      await fontsReady(page);
      const top = () => buttons(page).first().evaluate((button) => button.getBoundingClientRect().top + window.scrollY);
      const start = await top();
      for (const [text, errors] of lines) {
        await page.evaluate((codes) => {
          const angler = document.querySelector<HTMLMetaElement>('meta[name="angler-id"]')!.content;
          localStorage.clear();
          codes.forEach((error, index) => {
            const uuid = `00000000-0000-4000-8000-${String(index).padStart(12, '0')}`;
            localStorage.setItem(`s2f:catch-queue:${angler}:${uuid}`, JSON.stringify({ uuid, fish_id: '1', fish_name: 'Lingcod',
              spot_id: '1', bait: '', size: null, share: null, attempted: true, undone: false, error, caught_at: '2026-06-01T06:00:00.000Z' }));
          });
          window.dispatchEvent(new StorageEvent('storage', { key: null }));
        }, errors);
        await expect(status(page)).toHaveText(text);
        if (isMobile(testInfo)) expect.soft(await cutOff(page), `cut off at ${width}`).toEqual([]);
        expect.soft(await top(), `first button at ${width}: ${text}`).toBe(start);
        expect.soft(await tappable(buttons(page).nth(2)), `third button at ${width}`).toBe(1);
      }
      await page.evaluate(() => localStorage.clear());
    }
  });
});

// S2F-203 (flag offline_catch_queue): the normal catch form without signal.
test.describe('catch form offline (S2F-203)', () => {
  const SAVED = 'Saved on this phone. It will be sent when you have signal.';
  const NOT_SAVED = 'Not saved yet. Keep this page open and tap Save again when you have signal.';
  const EDITED = 'Saved on this phone as it was when you tapped Save. What you changed since is still here: Save logs it as another catch.';
  const HINT = 'No signal? A catch without a photo, notes or conditions is saved on this phone and sent later. You need signal to open this page.';
  const form = (page: Page) => page.locator('form.m3-form--catch');
  const status = (page: Page) => form(page).getByRole('status');
  const save = (page: Page) => form(page).locator('md-filled-button[type="submit"]');
  const share = (page: Page) => form(page).locator('md-checkbox[name="catch[public]"]');
  const species = (page: Page) => form(page).locator('.m3-combobox');
  const spotSelect = (page: Page) => form(page).locator('md-outlined-select[name="catch[spot_id]"]');
  const value = (page: Page, name: string) => form(page).locator(`[name="catch[${name}]"]`).last()
    .evaluate((field) => (field as HTMLInputElement).value);
  const uuid = (page: Page) => form(page).locator('[name="client_uuid"]').inputValue();
  const stored = (page: Page) => page.evaluate(() => Object.keys(localStorage).filter((key) => key.startsWith('s2f:catch-queue:')).length);

  async function atTheWater(browser: Browser, testInfo: TestInfo, options: { timezoneId?: string } = {}) {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const spotName = `No Bars Point ${run}`;
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: spotName, lat: 28.4, long: -81.3,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const page = await signedInPage(browser, anglers.angler, options);
    return { page, name: (fish as { name: string }).name, spotName, spotId: spot.id, email: anglers.angler.email };
  }

  async function fill(page: Page, name: string, values: Record<string, string> = {}): Promise<void> {
    const box = species(page).locator('md-outlined-text-field');
    await box.click();
    await box.pressSequentially(name);
    await species(page).locator('[role="option"]').filter({ hasText: name }).click();
    if (Object.keys(values).length) await fillDetails(page, values);
  }

  async function fillDetails(page: Page, values: Record<string, string>): Promise<void> {
    if (!(await form(page).locator('details').evaluate((details) => (details as HTMLDetailsElement).open))) {
      await form(page).locator('summary').click();
    }
    for (const [field, text] of Object.entries(values)) await typeInto(page, `#catch_${field}`, text);
  }

  const cards = (page: Page, name: string) => page.locator('turbo-frame[id^="catch_"]').filter({ hasText: name });

  async function logged(page: Page, name: string, count: number): Promise<void> {
    await page.goto('/catches');
    await expect(cards(page, name)).toHaveCount(count);
  }

  // The server gets every save; none of its answers reaches the phone.
  async function loseReplies(page: Page): Promise<{ reached: () => number; release: () => Promise<void> }> {
    let count = 0;
    await page.context().route('**/catches', async (route) => {
      if (route.request().method() !== 'POST') return route.fallback();
      if ((await route.fetch()).ok()) count += 1;
      return route.abort('connectionreset');
    });
    return { reached: () => count, release: () => page.context().unroute('**/catches') };
  }

  test('catch form offline: a simple catch waits and is logged once', async ({ browser }, testInfo) => {
    const { page, name, spotName, spotId } = await atTheWater(browser, testInfo, { timezoneId: 'America/Los_Angeles' });
    await page.goto('/catches/new');
    expect(await page.evaluate(() => new Date().getTimezoneOffset())).not.toBe(0);
    await expect(form(page)).toContainText(HINT);
    await expect(status(page)).toHaveText('');
    // In the phone's own time (S2F-230), which the catch keeps while it waits (S2F-231).
    const inPhoneTime = (text: string) => page.evaluate((local) => new Date(local).getTime(), text);
    const opened = await value(page, 'caught_at');
    expect(Math.abs(await inPhoneTime(opened) - Date.now())).toBeLessThan(3 * 60_000);

    await page.context().setOffline(true);
    await fill(page, name, { weight: '3.5', length: '18', bait_used: 'Wacky Senko' });
    await chooseOption(spotSelect(page), spotSelect(page).locator('md-select-option').filter({ hasText: spotName }));
    await share(page).click();
    await submitForm(page, save(page));
    await expect(status(page)).toHaveText(SAVED);
    expect(await stored(page)).toBe(1);
    expect(await page.evaluate(() => JSON.stringify(localStorage))).not.toContain(spotName);

    // Cleared, ready for the next fish, and Save works.
    for (const field of ['fish_id', 'weight', 'length', 'bait_used']) expect(await value(page, field)).toBe('');
    expect(Math.abs(await inPhoneTime(await value(page, 'caught_at')) - Date.now())).toBeLessThan(3 * 60_000);
    await expect(species(page).locator('md-outlined-text-field')).toHaveJSProperty('value', '');
    await expect(share(page)).toHaveJSProperty('checked', false);
    await expect(save(page)).toBeEnabled();
    await expect(save(page)).toHaveText('Save catch');
    await expect(page.locator('#spinner')).toBeHidden();
    await expect(status(page)).toBeInViewport();
    await expectFitsScreen(page);
    expect((await new AxeBuilder({ page }).include('form.m3-form--catch [role="status"]').analyze()).violations).toEqual([]);

    await page.context().setOffline(false);
    await expect.poll(() => stored(page)).toBe(0);
    await logged(page, name, 1);
    await expect(cards(page, name)).toContainText('3.5 lb · 18.0 in');
    await expect(cards(page, name)).toContainText(await page.evaluate((local) => new Date(local)
      .toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }), opened));
    await page.goto(`/catches/${((await cards(page, name).getAttribute('id')) as string).replace('catch_', '')}/edit`);
    expect(await value(page, 'caught_at')).toBe(opened);
    expect(await value(page, 'bait_used')).toBe('Wacky Senko');
    expect(await value(page, 'spot_id')).toBe(String(spotId));
    await expect(share(page)).toHaveJSProperty('checked', true);
  });

  test("catch form offline: a photo or notes keeps the form open and says it isn't saved", async ({ browser }, testInfo) => {
    const { page, name } = await atTheWater(browser, testInfo);
    await page.goto('/catches/new');
    await page.context().setOffline(true);
    await fill(page, name, { weight: '4.5', notes: 'Under the dock' });
    await submitForm(page, save(page));
    await expect(status(page)).toHaveText(NOT_SAVED);

    await form(page).locator('#catch_photo').setInputFiles({ name: 'catch.png', mimeType: 'image/png', buffer: pngFixture(`form ${runId(testInfo)}`) });
    await typeInto(page, '#catch_notes', '', { clear: true });
    await submitForm(page, save(page));
    await expect(status(page)).toHaveText(NOT_SAVED);
    await typeInto(page, '#catch_notes', 'Under the dock');
    expect(await stored(page)).toBe(0);
    expect(await value(page, 'weight')).toBe('4.5');
    await expect(species(page).locator('md-outlined-text-field')).toHaveJSProperty('value', name);
    await expect(form(page).locator('.m3-photo-feedback')).toBeVisible();
    await expect(save(page)).toBeEnabled();
    await expectFitsScreen(page);

    await page.context().setOffline(false);
    await submitForm(page, save(page));
    await expectFlash(page, 'Catch was successfully logged.');
    await logged(page, name, 1);
    await expect(cards(page, name)).toContainText('Under the dock');
    await expect(cards(page, name).locator('img').first()).toBeVisible();
    expect(await stored(page)).toBe(0);
  });

  test('catch form offline: a lost reply still logs one catch', async ({ browser }, testInfo) => {
    const { page, name } = await atTheWater(browser, testInfo);
    await page.goto('/catches/new');
    const lost = await loseReplies(page);

    // The phone sends this one again by itself, from any page.
    await fill(page, name, { weight: '2.5' });
    await submitForm(page, save(page));
    await expect(status(page)).toHaveText(SAVED);
    expect(lost.reached()).toBeGreaterThan(0);
    expect(await stored(page)).toBe(1);

    // This one the angler has to save again.
    await fill(page, name, { weight: '4.5', notes: 'Under the dock' });
    const named = await uuid(page);
    await submitForm(page, save(page));
    await expect(status(page)).toHaveText(NOT_SAVED);
    expect(await uuid(page)).toBe(named);
    await lost.release();
    await submitForm(page, save(page));
    await expectFlash(page, 'This catch was already saved. Open it to make changes.');

    await page.goto('/spots');
    await expect.poll(() => stored(page)).toBe(0);
    await logged(page, name, 2);
    await expect(cards(page, name).filter({ hasText: '2.5 lb' })).toHaveCount(1);
    await expect(cards(page, name).filter({ hasText: '4.5 lb' })).toHaveCount(1);
  });

  // S2F-205's notice, from the first page that sends a uuid.
  test('catch form offline: a catch deleted since is not logged again, and the empty logbook says so', async ({ browser }, testInfo) => {
    const { page, name } = await atTheWater(browser, testInfo);
    await page.goto('/catches');
    await page.getByRole('link', { name: /log your first catch/i }).click();
    const lost = await loseReplies(page);
    await fill(page, name, { notes: 'Under the dock' });
    await submitForm(page, save(page));
    await expect(status(page)).toHaveText(NOT_SAVED);
    await lost.release();

    const tab = await page.context().newPage();
    await logged(tab, name, 1);
    await tab.goto(`/catches/${((await cards(tab, name).getAttribute('id')) as string).replace('catch_', '')}/edit`);
    await answerDeleteConfirm(tab, tab.getByRole('link', { name: /delete catch/i }), 'accept');
    await expectFlash(tab, 'Catch was successfully deleted.');

    await submitForm(page, save(page));
    await expectFlash(page, 'This catch was deleted, so it was not logged again. To log it, start a new catch.');
    await expect(form(page)).toHaveCount(0);
    await expect(page.getByText('No catches logged yet')).toBeVisible();
    await logged(page, name, 0);
  });

  test('catch form offline: the next fish is a new catch, also after Back', async ({ browser }, testInfo) => {
    const { page, name, email } = await atTheWater(browser, testInfo);
    // The same person in the iOS app, where saving leaves the form's page.
    const context = await newVisitor(browser, { userAgent: NATIVE_USER_AGENT });
    const app = await context.newPage();
    await signIn(app, email);

    let count = 0;
    for (const phone of [page, app]) {
      await phone.goto('/catches/new');
      await fill(phone, name, { weight: '2.5' });
      const first = await uuid(phone);
      await submitForm(phone, save(phone));
      if (phone === page) await expectFlash(phone, 'Catch was successfully logged.');
      else await expect(phone).not.toHaveURL(/\/catches\/new$/);
      await logged(phone, name, count += 1);

      while (!new URL(phone.url()).pathname.endsWith('/catches/new')) await phone.goBack();
      await expect(form(phone)).toBeVisible();
      await expect.poll(() => uuid(phone)).toMatch(/^[0-9a-f-]{36}$/);
      expect(await uuid(phone)).not.toBe(first);
      if (phone === page) await fill(phone, name, { weight: '2.5' });
      else {
        // The browser puts back what was typed, but not the species picked.
        await expect.poll(() => value(phone, 'weight')).toBe('2.5');
        await expect(species(phone).locator('md-outlined-text-field')).toHaveJSProperty('value', name);
        await species(phone).locator('md-outlined-text-field').click();
        await phone.keyboard.press('ControlOrMeta+a');
        await phone.keyboard.press('Delete');
        await expect(species(phone).locator('md-outlined-text-field')).toHaveJSProperty('value', '');
        await fill(phone, name);
      }
      await submitForm(phone, save(phone));
      if (phone === page) await expectFlash(phone, 'Catch was successfully logged.');
      else await expect(phone).not.toHaveURL(/\/catches\/new$/);
      await logged(phone, name, count += 1);
    }

    // Two the same without signal, one after the other.
    await page.goto('/catches/new');
    await page.context().setOffline(true);
    for (const waiting of [1, 2]) {
      await fill(page, name, { weight: '2.5' });
      await submitForm(page, save(page));
      await expect(status(page)).toHaveText(SAVED);
      expect(await stored(page)).toBe(waiting);
    }
    await page.context().setOffline(false);
    await expect.poll(() => stored(page)).toBe(0);
    await logged(page, name, count + 2);
  });

  test('catch form offline: Save stops waiting after 20 seconds, but not for a photo', async ({ browser }, testInfo) => {
    const { page, name } = await atTheWater(browser, testInfo);
    await page.clock.install();
    await page.goto('/catches/new');
    // No answer until `answer` is called.
    let answer = () => {};
    const answered = new Promise<void>((resolve) => { answer = resolve; });
    await page.context().route('**/catches', async (route) => {
      if (route.request().method() !== 'POST') return route.fallback();
      await answered;
      return route.continue().catch(() => undefined);
    });

    await fill(page, name, { weight: '2.5' });
    await submitForm(page, save(page));
    await page.clock.fastForward(19_000);
    await expect(save(page)).toHaveAttribute('disabled');
    await expect(status(page)).toHaveText('');
    await page.clock.fastForward(1_500);
    await expect(status(page)).toHaveText(SAVED);
    await expect(save(page)).not.toHaveAttribute('disabled');

    await fill(page, name, { weight: '4.5' });
    await form(page).locator('#catch_photo').setInputFiles({ name: 'catch.png', mimeType: 'image/png', buffer: pngFixture(`slow ${runId(testInfo)}`) });
    await submitForm(page, save(page));
    await page.clock.fastForward(120_000);
    await expect(save(page)).toHaveAttribute('disabled');
    await expect(status(page)).toHaveText('');
    answer();
    await expectFlash(page, 'Catch was successfully logged.');
    await page.context().unroute('**/catches');
    await page.goto('/spots');
    await expect.poll(() => stored(page)).toBe(0);
    await logged(page, name, 2);
  });

  test('catch form offline: a double tap on Save keeps the catch and the message', async ({ browser }, testInfo) => {
    const { page, name, spotName } = await atTheWater(browser, testInfo);
    // A catch with a bait at the spot, so the next form opens prefilled.
    await page.goto('/catches/new');
    await chooseOption(spotSelect(page), spotSelect(page).locator('md-select-option').filter({ hasText: spotName }));
    await fill(page, name, { bait_used: 'Wacky Senko' });
    await submitForm(page, save(page));
    await expectFlash(page, 'Catch was successfully logged.');

    await page.goto('/catches/new');
    await expect(page.locator('#catch_prefill_note')).toContainText('Wacky Senko');
    await page.context().setOffline(true);
    await fill(page, name);
    await save(page).scrollIntoViewIfNeeded();
    const box = (await save(page).boundingBox())!;
    const tap = () => page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
    const starts = await page.evaluateHandle(() => {
      const seen = { count: 0 };
      document.addEventListener('turbo:submit-start', () => { seen.count += 1; });
      return seen;
    });
    await tap();
    await expect(status(page)).toHaveText(SAVED);
    // The same place, then the button wherever it is now, then with signal.
    await tap();
    await save(page).click();
    await page.context().setOffline(false);
    await save(page).click();
    await expect.poll(() => stored(page)).toBe(0);
    await expect(status(page)).toHaveText(SAVED);
    expect(await starts.evaluate((seen) => seen.count)).toBe(1);

    // The next fish is saved.
    await fill(page, name);
    await submitForm(page, save(page));
    await expectFlash(page, 'Catch was successfully logged.');
    await logged(page, name, 3);
  });

  // The card of waiting catches appears above the form, which used to push the
  // message off the screen. Phones without scroll anchoring are the worst case.
  test('catch form offline: in the logbook the message is on the screen, clear of the bars', async ({ browser }, testInfo) => {
    const { page, name } = await atTheWater(browser, testInfo);
    await page.clock.install();
    await page.goto('/catches');
    await page.addStyleTag({ content: '* { overflow-anchor: none !important; }' });
    await page.getByRole('link', { name: /log your first catch/i }).click();
    await fill(page, name);
    await fontsReady(page);

    // Every corner and the middle of the text can be seen and touched.
    const readable = () => status(page).evaluate((line) => {
      const range = document.createRange();
      range.selectNodeContents(line);
      return [...range.getClientRects()].filter(({ width }) => width > 0).every(({ left, right, top, bottom }) =>
        [[left + 1, top + 1], [right - 1, top + 1], [left + 1, bottom - 1], [right - 1, bottom - 1], [(left + right) / 2, (top + bottom) / 2]]
          .every(([x, y]) => document.elementFromPoint(x, y) === line));
    });
    const waitingCard = page.locator('[data-controller~="offline-waiting"]');

    // Save low on the screen, as it is when the form has just been filled in.
    if (isMobile(testInfo)) {
      await save(page).evaluate((button) => window.scrollBy({ top: button.getBoundingClientRect().bottom - innerHeight + 150, behavior: 'instant' }));
    } else {
      await page.evaluate(() => window.scrollTo({ top: 0, behavior: 'instant' }));
    }
    const box = (await save(page).boundingBox())!;
    const tap = () => page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
    await page.context().setOffline(true);
    await tap();
    await expect(status(page)).toHaveText(SAVED);
    await tap();
    await expect(waitingCard).toContainText('1 catch waiting');
    await page.clock.runFor(700);
    await expect(status(page)).toHaveText(SAVED);
    expect(await readable()).toBe(true);
    // The button is somewhere else now; it still sends nothing.
    await save(page).click();
    await expect(status(page)).toHaveText(SAVED);
    expect(await stored(page)).toBe(1);

    // The angler is back at the top when Save gives up.
    await page.context().setOffline(false);
    await expect.poll(() => stored(page)).toBe(0);
    await page.context().route('**/catches', (route) => (route.request().method() === 'POST' ? undefined : route.fallback()));
    await fill(page, name);
    await submitForm(page, save(page));
    await fillDetails(page, { weight: '2.5' });
    await page.evaluate(() => window.scrollTo({ top: 0, behavior: 'instant' }));
    const focused = () => page.evaluate(() => document.activeElement?.id);
    expect(await focused()).toBe('catch_weight');
    await page.clock.runFor(21_000);
    await expect(status(page)).toHaveText(EDITED);
    expect(await readable()).toBe(true);
    expect(await focused()).toBe('catch_weight');
  });

  test('catch form offline: what changes while Save waits is neither sent nor lost', async ({ browser }, testInfo) => {
    const { page, name } = await atTheWater(browser, testInfo);
    await page.clock.install();
    await page.goto('/catches/new');
    await page.context().route('**/catches', (route) => (route.request().method() === 'POST' ? undefined : route.fallback()));
    const shares = () => page.evaluate(() => Object.entries(localStorage).filter(([key]) => key.startsWith('s2f:catch-queue:'))
      .map(([, item]) => (JSON.parse(item) as { share: boolean }).share).sort());

    for (const ticked of [false, true]) {
      await page.goto('/catches/new');
      await fill(page, name, { weight: ticked ? '4.5' : '2.5' });
      if (ticked) await share(page).click();
      await submitForm(page, save(page));
      await share(page).click();
      await page.clock.fastForward(20_500);
      await expect(status(page)).toHaveText(EDITED);
      expect(await shares()).toEqual(ticked ? [false, true] : [false]);
      await expect(share(page)).toHaveJSProperty('checked', !ticked);
      expect(await value(page, 'weight')).toBe(ticked ? '4.5' : '2.5');
      await expectFitsScreen(page);
    }

    // The tick was meant for the first fish: with only the weight changed it goes.
    await page.goto('/catches/new');
    await fill(page, name, { weight: '6.5' });
    await share(page).click();
    await submitForm(page, save(page));
    await typeInto(page, '#catch_weight', '7.5', { clear: true });
    await page.clock.fastForward(20_500);
    await expect(status(page)).toHaveText(EDITED);
    expect(await shares()).toEqual([false, true, true]);
    await expect(share(page)).toHaveJSProperty('checked', false);
    expect(await value(page, 'weight')).toBe('7.5');
    await expect(species(page).locator('md-outlined-text-field')).toHaveJSProperty('value', name);

    await page.context().unroute('**/catches');
    await page.goto('/spots');
    await expect.poll(() => stored(page)).toBe(0);
    await logged(page, name, 3);
    for (const [weight, ticked] of [['2.5 lb', false], ['4.5 lb', true], ['6.5 lb', true]] as const) {
      await page.goto('/catches');
      const id = await cards(page, name).filter({ hasText: weight }).getAttribute('id');
      await page.goto(`/catches/${(id as string).replace('catch_', '')}/edit`);
      await expect(share(page)).toHaveJSProperty('checked', ticked);
    }
  });

  for (const [how, changed] of [['', false], [', also when something changed while Save waited', true]] as const) {
    test(`catch form offline: Back after a refused save brings nothing of the last fish back${how}`, async ({ browser }, testInfo) => {
      const { page, name } = await atTheWater(browser, testInfo);
      await page.goto('/catches/new');
      await form(page).locator('summary').click();
      await typeInto(page, '#catch_weight', '3.5');
      await typeInto(page, '#catch_bait_used', 'Wacky Senko');
      await typeInto(page, '#catch_notes', 'Under the dock');
      await share(page).click();
      await submitForm(page, save(page));
      await expect(form(page)).toContainText('Please fix the highlighted fields below.');
      await expect(share(page)).toHaveJSProperty('checked', true);

      await fill(page, name);
      await typeInto(page, '#catch_notes', '', { clear: true });
      if (changed) {
        await page.clock.install();
        await page.context().route('**/catches', (route) => (route.request().method() === 'POST' ? undefined : route.fallback()));
        await submitForm(page, save(page));
        await typeInto(page, '#catch_length', '18');
        await page.clock.fastForward(20_500);
        await expect(status(page)).toHaveText(EDITED);
        // Still on the screen, but for the tick.
        expect([await value(page, 'weight'), await value(page, 'bait_used')]).toEqual(['3.5', 'Wacky Senko']);
        await expect(share(page)).toHaveJSProperty('checked', false);
        await page.clock.fastForward(15_500); // the phone gives up its own first try
        await page.context().unroute('**/catches');
        await page.evaluate(() => window.dispatchEvent(new Event('online')));
      } else {
        await page.context().setOffline(true);
        await submitForm(page, save(page));
        await expect(status(page)).toHaveText(SAVED);
        await page.context().setOffline(false);
      }
      await expect.poll(() => stored(page)).toBe(0);

      // Within Turbo, so Back shows its copy of the page.
      await navigate(page, testInfo, '/spots');
      while (!new URL(page.url()).pathname.endsWith('/catches/new')) await page.goBack();
      await expect(form(page)).toBeVisible();
      await expect.poll(() => uuid(page)).toMatch(/^[0-9a-f-]{36}$/);
      for (const field of ['weight', 'length', 'bait_used', 'notes']) expect(await value(page, field), field).toBe('');
      // A species still picked when the angler left stays picked, by its own name.
      await expect(species(page).locator('md-outlined-text-field')).toHaveJSProperty('value', changed ? name : '');
      if (!changed) expect(await value(page, 'fish_id')).toBe('');
      await expect(share(page)).toHaveJSProperty('checked', false);
      await logged(page, name, 1);
    });
  }

  test('catch form offline: the edit form never queues, and a waiting catch is sent from another page', async ({ browser }, testInfo) => {
    const { page, name, spotId } = await atTheWater(browser, testInfo);
    await page.goto('/catches/new');
    await page.context().route('**/catches', (route) => (route.request().method() === 'POST'
      ? route.abort('connectionreset') : route.fallback()));
    await fill(page, name, { weight: '2.5' });
    await submitForm(page, save(page));
    await expect(status(page)).toHaveText(SAVED);
    await page.goto('/catches');
    await expect(page.locator('[data-controller~="offline-waiting"]')).toContainText('1 catch waiting');
    await expect(page.locator('[data-controller~="offline-waiting"]').getByRole('listitem')).toContainText(name);
    await page.context().unroute('**/catches');

    await page.goto(`/spots/${spotId}`);
    await expect.poll(() => stored(page)).toBe(0);
    await logged(page, name, 1);

    await page.goto(`/catches/${((await cards(page, name).getAttribute('id')) as string).replace('catch_', '')}/edit`);
    await expect(form(page)).not.toContainText('No signal?');
    await typeInto(page, '#catch_weight', '9.5', { clear: true });
    await page.context().setOffline(true);
    await submitForm(page, save(page));
    await expect(save(page)).not.toHaveAttribute('disabled');
    await expect(status(page)).toHaveCount(0);
    expect(await stored(page)).toBe(0);
    expect(await value(page, 'weight')).toBe('9.5');
  });
});

// S2F-230 (catch_local_time): "When?" is the phone's own time, and a catch
// keeps the day it was where the fish was caught. The server's clock is real,
// so the evening is yesterday's, 8:30 PM.
test.describe('catch times (S2F-230)', () => {
  const form = (page: Page) => page.locator('form.m3-form--catch');
  const field = (page: Page) => form(page).locator('#catch_caught_at');
  const shown = (page: Page) => field(page).evaluate((element) => (element as HTMLInputElement).value);
  const save = (page: Page) => submitForm(page, form(page).locator('md-filled-button[type="submit"]'));
  const cards = (page: Page, name: string) => page.locator('turbo-frame[id^="catch_"]').filter({ hasText: name });

  async function phoneIn(browser: Browser, testInfo: TestInfo, timezoneId: string) {
    const { anglers, fish } = await seedAnglers(runId(testInfo), [{ key: 'angler' }], { fish: true });
    const page = await signedInPage(browser, anglers.angler, { timezoneId });
    expect(await page.evaluate(() => new Date().getTimezoneOffset())).not.toBe(0);
    return { page, angler: anglers.angler, name: (fish as { name: string }).name };
  }

  async function pickSpecies(page: Page, name: string): Promise<void> {
    const box = form(page).locator('.m3-combobox md-outlined-text-field');
    await box.click();
    await box.pressSequentially(name);
    await form(page).locator('.m3-combobox [role="option"]').filter({ hasText: name }).click();
  }

  // Yesterday where the phone is: 8:30 PM as the field writes it, and the day as a card does.
  const yesterday = (page: Page) => page.evaluate(() => {
    const day = new Date();
    day.setDate(day.getDate() - 1);
    const pad = (part: number) => String(part).padStart(2, '0');
    return { evening: `${day.getFullYear()}-${pad(day.getMonth() + 1)}-${pad(day.getDate())}T20:30`,
      date: day.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }) };
  });
  // What a date and time picker leaves behind.
  const pick = (page: Page, text: string) => field(page).evaluate((element, value) => {
    (element as HTMLInputElement).value = value;
    element.dispatchEvent(new Event('input', { bubbles: true }));
  }, text);
  // The form is there and "When?" is about now, read in the phone's zone.
  const opensNow = (page: Page) => expect.poll(async () => Math.abs(await page.evaluate((text) => new Date(text).getTime(),
    await shown(page)) - Date.now()), { message: '"When?" is not the phone\'s own time' }).toBeLessThan(5 * 60_000);
  const editPath = async (page: Page, name: string) => {
    await page.goto('/catches');
    return `/catches/${((await cards(page, name).getAttribute('id')) as string).replace('catch_', '')}/edit`;
  };

  for (const zone of ['America/New_York', 'America/Los_Angeles']) {
    test(`catch time: an evening catch keeps its own day (${zone})`, async ({ browser }, testInfo) => {
      const { page, name } = await phoneIn(browser, testInfo, zone);

      // From the logbook, as an angler opens it, and left alone.
      await page.goto('/catches');
      await page.getByRole('link', { name: /log your first catch/i }).click();
      await opensNow(page);
      const opened = await shown(page);
      await pickSpecies(page, name);
      await save(page);
      await expectFlash(page, 'Catch was successfully logged.');
      await page.goto(await editPath(page, name));
      expect(await shown(page)).toBe(opened);

      // Changed to the evening before; Back does not convert the time again.
      const { evening, date } = await yesterday(page);
      await pick(page, evening);
      await save(page);
      await expect(page).toHaveURL(/\/catches(\/\d+\/edit)?$/);
      await expect.poll(async () => { await page.goto('/catches'); return cards(page, name).innerText(); }).toContain(date);

      await page.goto('/catches/new');
      await opensNow(page);
      await navigate(page, testInfo, '/spots');
      while (!new URL(page.url()).pathname.endsWith('/catches/new')) await page.goBack();
      await expect(form(page)).toBeVisible();
      await opensNow(page);
      await pickSpecies(page, name);
      await pick(page, evening);
      await save(page);
      await expectFlash(page, 'Catch was successfully logged.');
      await page.goto('/catches');
      await expect(cards(page, name)).toHaveCount(2);
      for (const card of await cards(page, name).all()) await expect(card).toContainText(date);
    });
  }

  // Back after a full page load: the browser loads the form again and puts back
  // what was in it.
  test('catch time: Back keeps what the angler left in the form', async ({ browser }, testInfo) => {
    const { page, name } = await phoneIn(browser, testInfo, 'America/Los_Angeles');
    const weight = form(page).locator('#catch_weight');
    const leaveAndBack = async () => {
      await page.goto('/spots');
      await page.goBack();
      await expect(page).toHaveURL(/\/catches\/new$/);
      await expect(form(page).locator('[data-controller="catch-zone"]')).toHaveValue('America/Los_Angeles');
    };

    // Left untouched: still about now, in the phone's time.
    await page.goto('/catches/new');
    await opensNow(page);
    await leaveAndBack();
    await opensNow(page);

    // Changed: kept, as the other fields are, however often the angler leaves.
    const { evening, date } = await yesterday(page);
    await pick(page, evening);
    await form(page).locator('details summary').click();
    await typeInto(page, '#catch_weight', '3.5');
    for (let times = 0; times < 2; times += 1) {
      await leaveAndBack();
      await expect(weight).toHaveJSProperty('value', '3.5');
      expect(await shown(page)).toBe(evening);
    }

    await pickSpecies(page, name);
    await save(page);
    await expectFlash(page, 'Catch was successfully logged.');
    await page.goto(await editPath(page, name));
    expect(await shown(page)).toBe(evening);
    await page.goto('/catches');
    await expect(cards(page, name)).toContainText(date);
  });

  test('catch time: a refused save keeps the time', async ({ browser }, testInfo) => {
    const { page, name } = await phoneIn(browser, testInfo, 'America/Los_Angeles');
    await page.goto('/catches/new');
    await opensNow(page);
    const { evening, date } = await yesterday(page);
    await pick(page, evening);
    await save(page);
    await expect(form(page)).toContainText('Please fix the highlighted fields below.');
    expect(await shown(page)).toBe(evening);

    await pickSpecies(page, name);
    await save(page);
    await expectFlash(page, 'Catch was successfully logged.');
    await page.goto(await editPath(page, name));
    expect(await shown(page)).toBe(evening);
    await page.goto('/catches');
    await expect(cards(page, name)).toContainText(date);
  });

  test('catch time: editing from another time zone changes nothing', async ({ browser }, testInfo) => {
    const { page, angler, name } = await phoneIn(browser, testInfo, 'America/Los_Angeles');
    await page.goto('/catches/new');
    await opensNow(page);
    const { evening, date } = await yesterday(page);
    await pick(page, evening);
    await pickSpecies(page, name);
    await save(page);
    await expectFlash(page, 'Catch was successfully logged.');
    const path = await editPath(page, name);

    const away = await signedInPage(browser, angler, { timezoneId: 'America/New_York' });
    await away.goto(path);
    expect(await shown(away)).toBe(evening);
    await typeInto(away, '#catch_notes', 'Under the dock');
    await save(away);
    await expect.poll(async () => { await away.goto('/catches'); return cards(away, name).innerText(); }).toContain('Under the dock');
    await expect(cards(away, name)).toContainText(date);
    await away.goto(path);
    expect(await shown(away)).toBe(evening);
  });

  // S2F-231: bite mode, and catches the phone kept.
  const speciesButton = (page: Page) => page.locator('.m3-bite-mode__species').getByRole('button').first();
  const zones = (page: Page) => page.locator('.m3-bite-mode [name="caught_at_zone"]')
    .evaluateAll((fields) => [...new Set(fields.map((input) => (input as HTMLInputElement).value))]);

  async function biteModeIn(browser: Browser, testInfo: TestInfo, timezoneId: string) {
    const { page, angler, name } = await phoneIn(browser, testInfo, timezoneId);
    const spot = await backdoor<{ id: number }>('spot', { user_id: angler.id, name: `Evening Bite ${runId(testInfo)}`, lat: 28.4,
      long: -81.3, visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    return { page, name, bitePath: `/catches/bite?spot_id=${spot.id}` };
  }

  for (const zone of ['America/New_York', 'America/Los_Angeles']) {
    test(`bite mode: a fish keeps the phone's time zone (${zone})`, async ({ browser }, testInfo) => {
      const { page, name, bitePath } = await biteModeIn(browser, testInfo, zone);
      const { evening, date } = await yesterday(page);
      await page.clock.install({ time: await page.evaluate((text) => new Date(text).getTime(), evening) });
      await page.goto(bitePath);
      await expect.poll(() => zones(page)).toEqual([zone]);

      await page.locator('.m3-bite-mode__bait-change summary').click();
      await page.getByLabel('Bait / lure').fill('Spinnerbait');
      await page.getByRole('button', { name: 'Use this bait' }).click();
      await expect(page.locator('#bite_bait')).toHaveText('Bait: Spinnerbait');
      expect(page.url()).not.toMatch(/zone|America/);
      await expect.poll(() => zones(page)).toEqual([zone]);

      const tapped = (await speciesButton(page).innerText()).trim();
      await speciesButton(page).click();
      await expect(page.locator('#bite_tally')).toContainText(`1 ${tapped}`);
      await page.locator('.m3-bite-mode__other summary').click();
      await page.locator('.m3-bite-mode__other select[name="fish_id"]').selectOption({ label: name });
      await page.locator('.m3-bite-mode__other').getByRole('button', { name: 'Log' }).click();
      await expect(page.locator('#bite_tally')).toContainText(`1 ${name}`);

      for (const fish of [tapped, name]) {
        const path = await editPath(page, fish);
        await expect(cards(page, fish)).toContainText(date);
        await page.goto(path);
        // The page's clock runs on while the test does.
        expect(await shown(page)).toMatch(new RegExp(`^${evening.slice(0, 14)}3\\d$`));
      }
    });
  }

  // The time is the server's now, so the zone is one where it is another day
  // than in UTC at the moment, whenever this runs.
  test('bite mode: a fish keeps the phone\'s time zone, without the offline queue', async ({ browser }, testInfo) => {
    const zone = new Date().getUTCHours() < 10 ? 'Pacific/Pago_Pago' : 'Pacific/Kiritimati';
    const { page, bitePath } = await biteModeIn(browser, testInfo, zone);
    await page.goto(bitePath);
    await expect.poll(() => zones(page)).toEqual([zone]);
    // What the page is with offline_catch_queue off: Turbo sends the taps.
    await page.locator('.m3-bite-mode').evaluate((element) => element.setAttribute('data-controller', 'catch-zone'));

    const today = () => page.evaluate(() => new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }));
    const sent = page.waitForRequest((request) => request.method() === 'POST' && new URL(request.url()).pathname === '/catches/bite');
    const days = [await today()];
    const tapped = (await speciesButton(page).innerText()).trim();
    await speciesButton(page).click();
    expect((await sent).headers()['content-type']).toContain('application/x-www-form-urlencoded');
    await expect(page.locator('#bite_tally')).toContainText(`1 ${tapped}`);
    days.push(await today()); // another one just past midnight

    const path = await editPath(page, tapped);
    await expect(cards(page, tapped)).toContainText(new RegExp(days.join('|')));
    await page.goto(path);
    await opensNow(page);
  });

  test('waiting catches: the form and bite mode show one kind of time', async ({ browser }, testInfo) => {
    const { page, name, bitePath } = await biteModeIn(browser, testInfo, 'America/Los_Angeles');
    const noAnswer = (route: Route) => (route.request().method() === 'POST' ? route.abort('connectionreset') : route.fallback());
    for (const url of ['**/catches', '**/catches/bite']) await page.context().route(url, noAnswer);

    // Both in the minute the form opened.
    await page.goto('/catches/new');
    await opensNow(page);
    const opened = await shown(page);
    await page.clock.setFixedTime(await page.evaluate((text) => new Date(text).getTime() + 20_000, opened));
    await pickSpecies(page, name);
    await save(page);
    await expect(form(page).getByRole('status')).toHaveText('Saved on this phone. It will be sent when you have signal.');
    await page.goto(bitePath);
    await expect.poll(() => zones(page)).toEqual(['America/Los_Angeles']);
    const tapped = (await speciesButton(page).innerText()).trim();
    await speciesButton(page).click();
    await expect(page.locator('.m3-bite-mode__waiting')).toHaveText('Saved on this phone. 2 waiting for signal.');

    await page.goto('/catches');
    const waiting = page.locator('[data-controller~="offline-waiting"]');
    const [time, date] = await page.evaluate((text) => [
      new Date(text).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' }),
      new Date(text).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' })], opened);
    await expect(waiting.locator('[data-slot="time"]')).toHaveText([time, time]);

    // Sent, both have that time and day in the logbook.
    for (const url of ['**/catches', '**/catches/bite']) await page.context().unroute(url);
    await page.evaluate(() => window.dispatchEvent(new Event('online')));
    await expect(waiting.locator('[data-offline-waiting-target="title"]')).toHaveText('2 sent');
    for (const fish of [name, tapped]) {
      const path = await editPath(page, fish);
      await expect(cards(page, fish)).toContainText(date);
      await page.goto(path);
      expect(await shown(page)).toBe(opened);
    }
  });
});

// S2F-240 (season_review): "Your 2026 on the water", from the angler's own
// logbook. The clock is real, so the year is always read from the date on a
// catch card and never assumed, and one journey's catches share one day.
test.describe('season review (S2F-240)', () => {
  type SeasonCatch = { species: string; spot?: string; bait?: string; length?: string; day?: string; time?: string };
  const season = (page: Page) => page.locator('#season_review');
  const cards = (page: Page) => page.locator('turbo-frame[id^="catch_"]');

  // Fills in and saves the open catch form. `day` (YYYY-MM-DD) dates it, at midnight or `time`.
  const saveCatch = async (page: Page, entry: SeasonCatch) => {
    if (entry.spot) {
      const select = page.locator('md-outlined-select[name="catch[spot_id]"]');
      await chooseOption(select, select.locator('md-select-option').filter({ hasText: entry.spot }));
    }
    const picker = page.locator('.m3-combobox');
    await picker.locator('md-outlined-text-field').click();
    await picker.locator('md-outlined-text-field').pressSequentially(entry.species);
    await picker.locator('[role="option"]').filter({ hasText: entry.species }).first().click();
    await page.locator('.m3-catch-details__summary').click();
    if (entry.bait) await typeInto(page, '#catch_bait_used', entry.bait, { clear: true });
    if (entry.length) await typeInto(page, '#catch_length', entry.length);
    if (entry.day) {
      const when = page.locator('md-outlined-text-field[name="catch[caught_at]"]');
      await when.evaluate((field, value) => { (field as HTMLInputElement).value = value; }, `${entry.day}T${entry.time ?? '00:00'}`);
    }
    await submitForm(page, page.locator('form[action="/catches"] md-filled-button[type="submit"]'));
    await expectFlash(page, 'Catch was successfully logged.');
  };

  // The date a card shows, in the parts the journeys compare with.
  const cardDay = async (card: Locator) => {
    const [, month, day, year] = /([A-Z][a-z]{2}) (\d{1,2}), (\d{4})/.exec(await card.innerText()) as RegExpExecArray;
    const number = 'JanFebMarAprMayJunJulAugSepOctNovDec'.indexOf(month) / 3 + 1;
    return { month, year, text: `${month} ${day}, ${year}`, iso: `${year}-${String(number).padStart(2, '0')}-${day.padStart(2, '0')}` };
  };

  const expectReadable = async (page: Page) => {
    await fontsReady(page);
    await expectFitsScreen(page);
    expect((await new AxeBuilder({ page }).include('#season_review').analyze()).violations).toEqual([]);
  };

  test('season review: a year of catches from the logbook', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const spotName = `Season Point ${run}`;
    const spot = await backdoor<{ id: number }>('spot', { user_id: anglers.angler.id, name: spotName, lat: 28.4, long: -81.3,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const angler = await signedInPage(browser, anglers.angler);
    const link = angler.getByRole('link', { name: /Your \d{4} season/ });

    // An empty logbook has no link.
    await angler.goto('/catches');
    await expect(angler.getByText('No catches logged yet')).toBeVisible();
    await expect(link).toHaveCount(0);

    await angler.goto('/catches/new');
    await saveCatch(angler, { species: 'Walleye', bait: 'Worm' });
    await angler.goto('/catches');
    const caught = await cardDay(cards(angler).first());
    for (const entry of [{ bait: 'Green Senko', length: '14' }, { bait: 'green  senko', length: '18' }]) {
      await angler.goto('/catches/new');
      await saveCatch(angler, { ...entry, species, spot: spotName, day: caught.iso });
    }

    // Every catch has the same year, so by the link's rule it opens that year.
    await angler.goto('/catches');
    await expect(cards(angler)).toHaveCount(3);
    await expect(link).toHaveText(new RegExp(`Your ${caught.year} season`));
    await link.click();
    await expect(angler).toHaveURL(new RegExp(`/logbook/${caught.year}$`));
    await expect(angler.getByRole('heading', { level: 1 })).toHaveText(`Your ${caught.year} on the water`);

    const page = season(angler);
    await expect(page.locator('#season_totals')).toHaveText(/3 catches\s+·\s+2 species/);
    const rows = page.locator('#season_species li');
    await expect(rows).toHaveCount(2);
    await expect(rows.nth(0)).toContainText(species);
    await expect(rows.nth(0)).toContainText('2 catches');
    await expect(rows.nth(0)).toContainText(`Best: 18 in · — · ${caught.text}`);
    await expect(rows.nth(1)).toContainText('Walleye');
    await expect(rows.nth(1)).toContainText('No size logged yet');
    await expect(page.getByRole('row')).toHaveCount(12);
    await expect(page.getByRole('row').filter({ hasText: caught.month }).getByRole('cell').last()).toHaveText('3');
    await expect(page.locator('#season_top_spot')).toContainText(spotName);
    await expect(page.locator('#season_top_spot')).toContainText('2 catches');
    await expect(page.locator('#season_top_spot a')).toHaveAttribute('href', new RegExp(`/spots/${spot.id}(-|$)`));
    await expect(page.locator('#season_baits')).toContainText('Green senko · 2 catches');
    await expect(page.locator('#season_baits')).toContainText('Worm · 1 catch');
    await expect(page.locator('#season_more')).toContainText('Missing a fish?');
    await expect(page).not.toContainText('Stubhaven');
    await expectReadable(angler);

    // To the other year (nothing logged), and back to the logbook.
    await page.getByRole('link', { name: /Your \d{4} season/ }).click();
    await expect(page).toContainText(/No catches logged in \d{4}\./);
    await expect(angler.getByRole('heading', { level: 1 })).not.toContainText(caught.year);
    await page.getByRole('link', { name: /logbook/i }).click();
    await expect(angler).toHaveURL(/\/catches$/);
  });

  test('season review: a thin year asks for the next catch', async ({ browser }, testInfo) => {
    const { anglers } = await seedAnglers(runId(testInfo), [{ key: 'angler' }]);
    const angler = await signedInPage(browser, anglers.angler);

    await angler.goto('/catches/new');
    await saveCatch(angler, { species: 'Walleye' });
    await angler.goto('/catches');
    const caught = await cardDay(cards(angler).first());

    await angler.goto(`/logbook/${caught.year}`);
    await expect(season(angler)).toContainText(`You logged 1 catch in ${caught.year}.`);
    await expect(season(angler)).not.toContainText('Catches by month');
    await expectReadable(angler);
    await season(angler).getByRole('link', { name: /log a catch/i }).click();
    // S2F-241: the button's marker reaches the form, for the admin count.
    await expect(angler).toHaveURL(/\/logbook\/catches\/new$/);
    await expect(angler.locator('form[action="/catches"] input[type="hidden"][name="from"]')).toHaveValue('season_review');
    await saveCatch(angler, { species: 'Walleye', day: caught.iso });

    await angler.goto(`/logbook/${caught.year}`);
    await expect(season(angler)).toContainText(`You logged 2 catches in ${caught.year}.`);
    await expect(season(angler)).not.toContainText('Missing a fish?');
  });

  // S2F-230: 8:30 PM on December 31 in Los Angeles is January 1 in UTC. Last
  // year (in UTC, as the page counts) always has a page and has always begun.
  test("season review: New Year's Eve in Los Angeles counts in the old year", async ({ browser }, testInfo) => {
    const { anglers } = await seedAnglers(runId(testInfo), [{ key: 'angler' }]);
    const angler = await signedInPage(browser, anglers.angler, { timezoneId: 'America/Los_Angeles' });
    const year = new Date().getUTCFullYear() - 1;

    await angler.goto('/catches/new');
    await expect(angler.locator('[name="catch[caught_at_zone]"]')).toHaveValue('America/Los_Angeles');
    await saveCatch(angler, { species: 'Walleye', day: `${year}-12-31`, time: '20:30' });
    await angler.goto('/catches');
    expect((await cardDay(cards(angler).first())).text).toBe(`Dec 31, ${year}`);

    await angler.goto(`/logbook/${year}`);
    await expect(season(angler)).toContainText(`You logged 1 catch in ${year}.`);
    await angler.goto(`/logbook/${year + 1}`);
    await expect(season(angler)).toContainText(`No catches logged in ${year + 1}.`);
  });
});

test.describe('my baits (S2F-250)', () => {
  type BaitCatch = { species: string; bait?: string; spot?: string; length?: string; day?: string };
  const baits = (page: Page) => page.locator('#my_baits');
  const cards = (page: Page) => page.locator('turbo-frame[id^="catch_"]');
  const baitsLink = (page: Page) => page.getByRole('link', { name: 'Your baits' });

  // Logs a catch through the form. `day` (YYYY-MM-DD) dates it, at midnight.
  const logBait = async (page: Page, entry: BaitCatch) => {
    await page.goto('/catches/new');
    await fillBait(page, entry);
  };

  // Fills in and saves the form that is open.
  const fillBait = async (page: Page, entry: BaitCatch) => {
    if (entry.spot) {
      const select = page.locator('md-outlined-select[name="catch[spot_id]"]');
      await chooseOption(select, select.locator('md-select-option').filter({ hasText: entry.spot }));
    }
    const picker = page.locator('.m3-combobox');
    await picker.locator('md-outlined-text-field').click();
    await picker.locator('md-outlined-text-field').pressSequentially(entry.species);
    await picker.locator('[role="option"]').filter({ hasText: entry.species }).first().click();
    await page.locator('.m3-catch-details__summary').click();
    if (entry.bait) await typeInto(page, '#catch_bait_used', entry.bait, { clear: true });
    if (entry.length) await typeInto(page, '#catch_length', entry.length);
    if (entry.day) {
      const when = page.locator('md-outlined-text-field[name="catch[caught_at]"]');
      await when.evaluate((field, value) => { (field as HTMLInputElement).value = value; }, `${entry.day}T00:00`);
    }
    await submitForm(page, page.locator('form[action="/catches"] md-filled-button[type="submit"]'));
    await expectFlash(page, 'Catch was successfully logged.');
  };

  // The day a card shows: the month as the page names it, and the form's own date.
  const cardDay = async (card: Locator) => {
    const [, month, day, year] = /([A-Z][a-z]{2}) (\d{1,2}), (\d{4})/.exec(await card.innerText()) as RegExpExecArray;
    const number = 'JanFebMarAprMayJunJulAugSepOctNovDec'.indexOf(month) / 3 + 1;
    return { month, iso: `${year}-${String(number).padStart(2, '0')}-${day.padStart(2, '0')}` };
  };

  const expectReadable = async (page: Page) => {
    await fontsReady(page);
    await expectFitsScreen(page);
    expect((await new AxeBuilder({ page }).include('#my_baits').analyze()).violations).toEqual([]);
  };

  test('my baits: what each bait has caught, from the logbook', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers, fish } = await seedAnglers(run, [{ key: 'angler' }], { fish: true });
    const species = (fish as { name: string }).name;
    const spotName = `Bait Point ${run}`;
    await backdoor('spot', { user_id: anglers.angler.id, name: spotName, lat: 28.4, long: -81.3,
      visibility: 'private_spot', city: 'Stubhaven', state: 'Florida' });
    const angler = await signedInPage(browser, anglers.angler);

    // One long word as a bait: it has to stay inside the card on a phone.
    await logBait(angler, { species: 'Walleye', bait: 'Worm'.repeat(20) });
    await angler.goto('/catches');
    const caught = await cardDay(cards(angler).first());
    await logBait(angler, { species, bait: 'Green Senko', length: '14', spot: spotName, day: caught.iso });
    await logBait(angler, { species, bait: 'green  senko', length: '18', spot: spotName, day: caught.iso });
    await logBait(angler, { species: 'Walleye', bait: 'GREEN SENKO', spot: spotName, day: caught.iso });

    // On a phone both logbook links are whole and apart.
    await angler.setViewportSize({ width: 390, height: 844 });
    await angler.goto('/catches');
    await expect(cards(angler)).toHaveCount(4);
    await fontsReady(angler);
    await expectFitsScreen(angler);
    const boxes = [];
    for (const link of [angler.getByRole('link', { name: /Your \d{4} season/ }), baitsLink(angler)]) {
      await expect(link).toBeVisible();
      expect(await link.evaluate((element) => element.scrollWidth <= element.clientWidth), 'the label is not cut off').toBe(true);
      const box = (await link.boundingBox())!;
      expect(box.x).toBeGreaterThanOrEqual(0);
      expect(box.x + box.width).toBeLessThanOrEqual(390);
      boxes.push(box);
    }
    const [season, own] = boxes;
    expect(season.x + season.width <= own.x || season.y + season.height <= own.y, 'the links do not overlap').toBe(true);

    // Narrower phones wrap them onto two lines: still a gap between the two.
    for (const width of [360, 320]) {
      await angler.setViewportSize({ width, height: 844 });
      await expectFitsScreen(angler);
      const first = (await angler.getByRole('link', { name: /Your \d{4} season/ }).boundingBox())!;
      const second = (await baitsLink(angler).boundingBox())!;
      const gap = Math.max(second.x - (first.x + first.width), second.y - (first.y + first.height));
      expect(gap, `the links do not touch at ${width} px`).toBeGreaterThanOrEqual(4);
    }
    await angler.setViewportSize({ width: 390, height: 844 });

    await baitsLink(angler).click();
    await expect(angler).toHaveURL(/\/logbook\/baits$/);
    await expect(angler.getByRole('heading', { level: 1 })).toHaveText('Your baits');
    const rows = baits(angler).getByRole('listitem');
    await expect(rows).toHaveCount(2);
    await expect(rows.nth(0).locator('strong')).toHaveText('Green senko');
    await expect(rows.nth(0)).toContainText('3 catches · 1 spot');
    await expect(rows.nth(0)).toContainText(`2 species: ${species} (2), Walleye (1)`);
    await expect(rows.nth(0)).toContainText(`Best month: ${caught.month}`);
    await expect(rows.nth(0)).toContainText(`Biggest: ${species}, 18 in`);
    await expect(rows.nth(1)).toContainText('1 catch');
    await expect(rows.nth(1)).toContainText('Species: Walleye');
    await expect(rows.nth(1)).toContainText('No size logged yet');
    await expect(rows.nth(1)).not.toContainText('Best month');
    await expect(baits(angler)).toContainText('Different spellings are listed separately');
    await expect(baits(angler)).not.toContainText('Bait Point');
    await expect(baits(angler)).not.toContainText('Stubhaven');
    await expectReadable(angler);

    await rows.nth(0).getByRole('link').click();
    await expect(angler).toHaveURL(/\/catches\/\d+$/);
    await angler.goto('/logbook/baits');
    await expect(baits(angler).getByRole('link', { name: /log a catch/i })).toBeVisible();
    await baits(angler).getByRole('link', { name: /back to your logbook/i }).click();
    await expect(angler).toHaveURL(/\/catches$/);
  });

  test('my baits: no bait yet, says where to add one', async ({ browser }, testInfo) => {
    const { anglers } = await seedAnglers(runId(testInfo), [{ key: 'angler' }]);
    const angler = await signedInPage(browser, anglers.angler);

    // An empty logbook has no link; one catch, bait or not, brings it.
    await angler.goto('/catches');
    await expect(angler.getByText('No catches logged yet')).toBeVisible();
    await expect(baitsLink(angler)).toHaveCount(0);
    await logBait(angler, { species: 'Walleye' });
    await angler.goto('/catches');
    await baitsLink(angler).click();

    await expect(baits(angler)).toContainText('No baits in your logbook yet.');
    await expect(baits(angler)).toContainText('open Add details and fill in Bait / lure');
    await expectReadable(angler);
    await baits(angler).getByRole('link', { name: /log a catch/i }).click();
    // S2F-251: the button's marker reaches the form, for the admin count.
    await expect(angler).toHaveURL(/\/logbook\/baits\/catches\/new$/);
    await expect(angler.locator('form[action="/catches"] input[type="hidden"][name="from"]')).toHaveValue('my_baits');
    await fillBait(angler, { species: 'Walleye', bait: 'Worm' });
    await angler.goto('/logbook/baits');
    await expect(baits(angler).getByRole('listitem')).toContainText('Worm');
  });
});
