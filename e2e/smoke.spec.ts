import { test, expect } from './guard';
import { expectFlash, mailFor, submitSignIn, typeInto } from './support/journey';
import { bootedLocally, confirmSignup, onSignIn, signupAddress, sweepSignups } from './support/smoke';

// The production smoke suite's core: can a visitor reach the public pages, can
// the smoke account sign in, use the signed-in pages and sign out, and can a
// new angler sign up? Sign-in itself is e2e/auth.setup.ts, which runs first.
//
// Every check asserts the HTTP status of the page AND something only the real
// page renders, because a URL assertion alone also passes on an error page.
// Anything a test writes is declared to the guard (e2e/guard.ts) on that test;
// everything else is read-only, and no test can send Skipper a prompt.

// Logged-out surfaces. Clear the stored auth so these run as a guest.
test.describe('as a guest', () => {
  test.use({ storageState: { cookies: [], origins: [] } });

  test('the landing page renders with both auth forms', async ({ page }) => {
    const response = await page.goto('/');
    expect(response?.status()).toBe(200);
    await expect(page.locator('form[action="/users/sign_in"]')).toHaveCount(1);
    await expect(page.locator('form[action="/users"]')).toHaveCount(1);
  });

  test('the sign-in page renders the login form', async ({ page }) => {
    const response = await page.goto('/users/sign_in');
    expect(response?.status()).toBe(200);
    await expect(page.locator('#user_email')).toBeVisible();
    await expect(page.locator('#user_password')).toBeVisible();
    await expect(page.locator('md-filled-button[type="submit"]')).toBeVisible();
  });

  test('the public fishing-spots directory renders and links to a spot page that renders', async ({ page }) => {
    const response = await page.goto('/fishing-spots');
    expect(response?.status()).toBe(200);

    const spotLink = page.locator('a[href^="/fishing-spots/"]:not([href*="/state/"]):not([href*="/city/"]):not([href$="/map"])').first();
    await expect(spotLink).toBeVisible();
    const href = await spotLink.getAttribute('href');

    const spot = await page.goto(href!);
    expect(spot?.status()).toBe(200);
    await expect(page.locator('h1')).toBeVisible();
  });

  // The signed-in app is closed to guests: each surface sends them to sign in
  // rather than rendering (or erroring).
  for (const path of ['/feed', '/discover', '/spots', '/catches', '/me/edit']) {
    test(`${path} sends a guest to sign in`, async ({ page }) => {
      const response = await page.goto(path);
      expect(response?.status()).toBe(200);
      expect(new URL(page.url()).pathname).not.toBe(path);
      await expect(page.locator('form[action="/users/sign_in"]')).toHaveCount(1);
    });
  }
});

// Signed-in surfaces, using the session saved by global-setup: the smoke
// account got through sign-in (Turnstile bypass) and the terms gate, and each
// page renders for it instead of erroring or bouncing back to sign-in.
test.describe('as the smoke account', () => {
  const pages: Array<[name: string, path: string, landmark: (page: import('@playwright/test').Page) => import('@playwright/test').Locator]> = [
    ['feed', '/feed', (page) => page.locator("[aria-label='Filter feed by type']")],
    ['discover', '/discover', (page) => page.getByRole('link', { name: /find anglers/i }).first()],
    ['spots', '/spots', (page) => page.getByRole('link', { name: /new spot/i }).first()],
    ['catch logbook', '/catches', (page) => page.getByRole('link', { name: /log a catch/i }).first()],
    ['trophy case', '/trophies', (page) => page.getByRole('heading', { name: /trophy case/i })],
    ['anglers directory', '/profiles', (page) => page.locator('main, [role="main"], body').first()],
    ['profile editor', '/me/edit', (page) => page.getByRole('heading', { name: /edit profile/i })],
  ];

  for (const [name, path, landmark] of pages) {
    test(`${name} renders`, async ({ page }) => {
      const response = await page.goto(path);
      expect(response?.status()).toBe(200);
      // Not bounced to sign-in, and not signed out by the terms gate.
      expect(new URL(page.url()).pathname).toBe(path);
      await expect(landmark(page)).toBeVisible();
      // Still signed in: the app chrome offers the signed-in navigation.
      await expect(page.locator('a[href="/feed"]').first()).toBeAttached();
    });
  }

  // Opening Skipper is free; asking it something is a paid Azure call. The
  // page must offer the prompt box, and the guard would abort (and fail on) any
  // POST to it, so no prompt can be sent from here.
  test.describe('Skipper', () => {
    test.use({ guard: { allowSkipperPage: true } });

    test('the Skipper page opens with its prompt box, and no prompt is sent', async ({ page }) => {
      const prompts: string[] = [];
      page.on('request', (request) => {
        if (request.method() !== 'GET' && new URL(request.url()).pathname.startsWith('/ai')) prompts.push(request.url());
      });

      const response = await page.goto('/ai/fishing_guide');
      expect(response?.status()).toBe(200);
      expect(new URL(page.url()).pathname).toBe('/ai/fishing_guide');
      await expect(page.locator('#new-message-form #prompt-input')).toBeVisible();
      await expect(page.locator('#new-message-form md-filled-button[type="submit"]')).toBeVisible();

      expect(prompts).toEqual([]);
    });
  });

  test('the session belongs to the smoke account and is not an admin', async ({ page }) => {
    const response = await page.goto('/admin');
    // Admin surfaces are closed to it: never a rendered admin page.
    expect(new URL(page.url()).pathname).not.toMatch(/^\/admin/);
    expect(response?.status()).toBe(200);
  });
});

// Signing out, in a browser of its own that starts from the saved session (the
// other tests keep theirs: sessions live in the cookie, and this one's cookie
// is the one that gets cleared).
test.describe('signing out', () => {
  test.use({ guard: { allowWrites: ['POST /users/sign_out'] } });

  test('the smoke account signs out and member pages ask for sign-in again', async ({ page }) => {
    const menu = await page.goto('/menu');
    expect(menu?.status()).toBe(200);

    await page.locator('.app-menu__signout').click();
    await expect.poll(() => onSignIn(page)).toBe(true);

    for (const path of ['/feed', '/spots', '/me/edit']) {
      await page.goto(path);
      expect(await onSignIn(page), `${path} after sign-out`).toBe(true);
    }
  });
});

// Sign-up, through the real form. The account is a throwaway on an address the
// server reserves for this (lib/smoke_gate.rb): under `.invalid`, so it cannot
// receive mail, flagged as a smoke account from the moment it exists (no mail
// is sent to it, and it is in no listing or metric), confirmed through a
// token-authenticated hook instead of an emailed link, and deleted before the
// test ends. Whatever an earlier, crashed run left behind is swept first.
test.describe('signing up', () => {
  test.use({
    storageState: { cookies: [], origins: [] },
    guard: { allowWrites: ['POST /users', 'POST /users/sign_in'], smokeToken: true },
  });
  test.setTimeout(120_000);

  test('a new angler signs up, confirms, signs in to the feed, and is removed again', async ({ page, request }) => {
    const email = signupAddress();
    const password = `Smoke-${email.slice(13, 29)}!`;
    const field = (name: string) => `form[action="/users"] md-outlined-text-field[name="user[${name}]"]`;
    await sweepSignups(request);

    try {
      // The landing page opens on the sign-up form.
      const landing = await page.goto('/');
      expect(landing?.status()).toBe(200);
      const signUp = page.locator('form[action="/users"]');
      await typeInto(page, field('email'), email);
      await typeInto(page, field('password'), password);
      await typeInto(page, field('password_confirmation'), password);
      await typeInto(page, field('birthdate'), '01151990', { expected: '1990-01-15' });

      // The form has a submit-timing trap: sent back within four seconds of
      // being rendered, it is treated as a bot.
      // sleep-ok: the four seconds are the behaviour under test; there is nothing on the page to wait for
      await page.waitForTimeout(4_500);

      // Terms not ticked: refused, with the reason on the page.
      await signUp.locator('md-filled-button[type="submit"]').click();
      await expect(page.getByText(/agreed to terms must be accepted/i).first()).toBeVisible();
      // No account yet: there is nothing to confirm.
      expect(await confirmSignup(request, email)).toBe(404);
      // The refusal is a new page: its text shows before its deferred scripts
      // have run. Not 'load': that would also wait for Turnstile's third-party
      // script. typeInto also waits for the Material fields to be defined.
      await page.waitForLoadState('domcontentloaded');

      // Terms ticked: the account is created and waits for its email check.
      await typeInto(page, field('password'), password);
      await typeInto(page, field('password_confirmation'), password);
      await signUp.locator('md-checkbox[name="user[agreed_to_terms]"]').click();
      await page.waitForTimeout(4_500); // sleep-ok: the same four-second trap, on the re-rendered form
      await signUp.locator('md-filled-button[type="submit"]').click();
      await expectFlash(page, /confirmation link has been sent/i);

      // Unconfirmed accounts cannot sign in.
      await submitSignIn(page, email, password);
      await expectFlash(page, /confirm your email address/i);
      expect(await onSignIn(page)).toBe(true);

      // Confirmed (the hook stands in for the emailed link), the same
      // credentials reach the feed: terms were accepted at sign-up, so the
      // terms gate lets the account through.
      expect(await confirmSignup(request, email)).toBe(204);
      await submitSignIn(page, email, password);
      await expect(page).toHaveURL(/\/feed$/, { timeout: 15_000 });
      await expect(page.locator("[aria-label='Filter feed by type']")).toBeVisible();

      // Where the mail can be seen (the CI boot sends over SMTP to a local
      // sink), none was sent to the account: no confirmation, no welcome.
      if (bootedLocally && process.env.E2E_JOURNEYS === '1') {
        // sleep-ok: proving that no mail is sent needs a wait longer than the queue's 1s polling interval
        await page.waitForTimeout(3_000);
        expect(await mailFor(email)).toEqual([]);
      }
    } finally {
      // Always: remove the account.
      await sweepSignups(request, email);
    }

    // Removed means removed: the account is not there to remove again.
    expect(await sweepSignups(request, email)).toBe(0);
  });
});
