import { test, expect, type Page } from '@playwright/test';
import { PASSWORD, newVisitor, runId, seedAnglers } from '../support/journey';

// Keyboard-only walks: the three things an angler does most, done without a
// pointer. Only Tab, Shift+Tab, Enter, Space and typing; no click, no
// programmatic focus. Each step asserts where focus landed, so a control that
// drops out of the tab order, a focus trap, or a form that cannot be submitted
// from the keyboard fails here. Both viewports (the `gates-*` projects).

// Presses Tab until focus is on (or inside) an element matching `selector`.
async function tabTo(page: Page, selector: string, what: string, limit = 80): Promise<void> {
  const focused = () => page.evaluate((css) => document.activeElement?.closest(css) !== null
    && document.activeElement !== document.body, selector);
  for (let presses = 0; presses < limit; presses += 1) {
    if (await focused()) {
      // What has focus must be on screen: focus on a hidden control is a trap.
      const shown = await page.evaluate(() => (document.activeElement?.getClientRects().length ?? 0) > 0);
      expect(shown, `${what} is visible when focused`).toBe(true);
      return;
    }
    await page.keyboard.press('Tab');
  }
  expect(await focused(), `${what} (${selector}) reachable with Tab within ${limit} presses`).toBe(true);
}

// Focus that the page itself is expected to move (no key pressed).
async function expectFocusOn(page: Page, selector: string, what: string): Promise<void> {
  await expect.poll(() => page.evaluate((css) => document.activeElement?.closest(css) !== null, selector),
    { message: `${what} (${selector}) has focus`, timeout: 3_000 }).toBe(true);
}

test.describe.configure({ mode: 'parallel' });

test.describe('keyboard only', () => {
  test('sign in', async ({ browser }, testInfo) => {
    const { anglers } = await seedAnglers(runId(testInfo), [{ key: 'keys' }]);
    const page = await (await newVisitor(browser)).newPage();
    await page.goto('/users/sign_in');

    await tabTo(page, '#user_email', 'email field');
    await page.keyboard.type(anglers.keys.email);
    await page.keyboard.press('Tab');
    await tabTo(page, '#user_password', 'password field', 3);
    await page.keyboard.type(PASSWORD);
    // Enter in a field submits the form, as in any native form.
    await page.keyboard.press('Enter');

    await expect(page).toHaveURL(/\/feed$/);
    await page.context().close();
  });

  test('sign in with a wrong password says so, and focus can go on', async ({ browser }, testInfo) => {
    const { anglers } = await seedAnglers(runId(testInfo), [{ key: 'keys' }]);
    const page = await (await newVisitor(browser)).newPage();
    await page.goto('/users/sign_in');

    await tabTo(page, '#user_email', 'email field');
    await page.keyboard.type(anglers.keys.email);
    await tabTo(page, '#user_password', 'password field');
    await page.keyboard.type('not-the-password');
    await page.keyboard.press('Enter');

    // The error is announced at once: a failure flash is an alert, not a polite status.
    const flash = page.locator('#flash [role="alert"]').filter({ hasText: /invalid email or password/i });
    await expect(flash.first()).toBeVisible();
    // A failed sign-in lands on the landing page's log-in tab.
    await tabTo(page, '#login_user_email, #user_email', 'email field after the error');
    await page.keyboard.type('x');
    await page.context().close();
  });

  test('create a spot', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'keys' }]);
    const page = await (await newVisitor(browser)).newPage();
    await page.goto('/users/sign_in');
    await tabTo(page, '#user_email', 'email field');
    await page.keyboard.type(anglers.keys.email);
    await tabTo(page, '#user_password', 'password field');
    await page.keyboard.type(PASSWORD);
    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(/\/feed$/);

    await page.goto('/spots');
    await tabTo(page, 'a[href="/spots/new"]', 'New Spot link');
    await page.keyboard.press('Enter');
    // The form opens in place and takes focus (the name field is autofocus).
    await expectFocusOn(page, '#spot_name', 'spot name field');
    await page.keyboard.type(`Keyboard Cove ${run}`);
    await tabTo(page, '#spot_text', 'description field');
    await page.keyboard.type('Reached without a mouse.');
    await tabTo(page, 'form[action="/spots"] md-filled-button[type="submit"]', 'Save button');
    await page.keyboard.press('Enter');

    await expect(page.getByText(`Keyboard Cove ${run}`).first()).toBeVisible();
    await expect(page).toHaveURL(/\/spots(\/\d+)?$/);
    await page.context().close();
  });

  test('write a post', async ({ browser }, testInfo) => {
    const run = runId(testInfo);
    const { anglers } = await seedAnglers(run, [{ key: 'keys' }]);
    const page = await (await newVisitor(browser)).newPage();
    await page.goto('/users/sign_in');
    await tabTo(page, '#user_email', 'email field');
    await page.keyboard.type(anglers.keys.email);
    await tabTo(page, '#user_password', 'password field');
    await page.keyboard.type(PASSWORD);
    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(/\/feed$/);

    await tabTo(page, '.m3-composer__trigger', 'composer button');
    await page.keyboard.press('Enter');
    // Opening the composer moves focus into it: no hunting for the field.
    await expectFocusOn(page, '#post_body', 'post text field');
    await page.keyboard.type(`Posted from the keyboard ${run}`);
    await tabTo(page, '#post_composer md-filled-button[type="submit"]', 'Share button');
    await page.keyboard.press('Enter');

    await expect(page.locator('.m3-post-card').filter({ hasText: `Posted from the keyboard ${run}` }).first()).toBeVisible();
    await page.context().close();
  });
});
