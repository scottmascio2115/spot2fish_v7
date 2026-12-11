import { test, expect } from './guard';
import { submitSignIn } from './support/journey';
import { AUTH_FILE, onSignIn, smokeAccount } from './support/smoke';

// Runs before every other smoke spec (the `setup` project in
// playwright.config.ts): the dedicated smoke account signs in through the real
// form, and the session is saved for the specs that follow
// (global-teardown.ts deletes it).
//
// Sign-in attempts are counted against the account (five per twenty minutes,
// ten failures to a pause), so this file makes exactly two per run: one wrong
// password, then the right one, which also clears the failure count.
test.describe.configure({ mode: 'serial' });
test.use({
  storageState: { cookies: [], origins: [] },
  guard: { allowWrites: ['POST /users/sign_in'], smokeToken: true },
});

test('a wrong password is refused', async ({ page }) => {
  const { email, password } = smokeAccount();

  await submitSignIn(page, email, `${password}-wrong`);

  await expect(page.getByText(/invalid email or password/i).first()).toBeVisible();
  expect(await onSignIn(page)).toBe(true);
  // Refused means refused: a member page still asks for sign-in.
  await page.goto('/feed');
  expect(await onSignIn(page)).toBe(true);
});

test('the smoke account signs in through the real form and lands on the feed', async ({ page, context }) => {
  const { email, password } = smokeAccount();

  await submitSignIn(page, email, password);

  // A failed sign-in bounces to the landing page (wrong password, Turnstile
  // bypass not honored); an account that has not agreed to the terms is signed
  // straight back out. Either way this is not the feed.
  await expect(page).toHaveURL(/\/feed$/, { timeout: 15_000 });
  await expect(page.locator("[aria-label='Filter feed by type']")).toBeVisible();

  await context.storageState({ path: AUTH_FILE });
});
