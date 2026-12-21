import { test, expect } from './guard';
import { bootedLocally } from './support/smoke';

// Read-only smoke coverage for recently added UI, run against a DEPLOYED env via
// the saved smoke session (see playwright.config.ts / global-setup.ts). These add
// nothing and delete nothing, so they are safe to run on the scheduled prod smoke.
// Deterministic behaviour is covered by the RSpec system specs; here we just
// confirm the new surfaces render and the key flow works against the live DOM.
test.describe('authenticated feature smoke', () => {
  // Preset avatar picker + photo-upload feedback live on the profile editor.
  test('profile editor exposes the photo upload controls', async ({ page }) => {
    await page.goto('/me/edit');
    await expect(page).not.toHaveURL(/sign_in/);

    // "Change photo" upload control is always present.
    await expect(page.getByText(/change photo/i)).toBeVisible();

    // The "photo selected" feedback block is rendered (hidden until a file is
    // chosen) by app/views/shared/_photo_feedback.html.erb.
    await expect(page.locator('.m3-photo-feedback')).toHaveCount(1);

    // The 10-image preset gallery shows only when the account has no avatar yet.
    const picker = page.locator('.m3-avatar-picker');
    if (await picker.count()) {
      await expect(picker.locator('.m3-avatar-picker__img')).toHaveCount(10);
    }
  });

  // Content-type segmented filter on the home feed
  // (All / Posts / My Spots / Public Spots / Catches / Videos).
  test('feed content-type filter renders and narrows the feed by type', async ({ page }) => {
    await page.goto('/feed');
    await expect(page).not.toHaveURL(/sign_in/);

    const filter = page.locator("[aria-label='Filter feed by type']");
    await expect(filter).toBeVisible();
    for (const label of ['All', 'Posts', 'My Spots', 'Public Spots', 'Catches', 'Videos']) {
      await expect(filter.getByText(label, { exact: true })).toBeVisible();
    }

    // Selecting a segment is a server-side navigation carrying ?type=. The
    // segments are anchors with role="tab" (shared/_content_filter).
    await filter.getByRole('tab', { name: /my spots/i }).click();
    await expect(page).toHaveURL(/[?&]type=my_spots/);
    await expect(filter.locator('.m3-segmented__segment--active')).toContainText('My Spots');
  });

  // The same segmented filter on an angler's profile, including the Catches tab.
  test('profile content-type filter exposes the Catches tab', async ({ page }) => {
    await page.goto('/profiles');
    await expect(page).not.toHaveURL(/sign_in/);

    const anglerLink = page.locator('a[href^="/profiles/"]').first();
    if ((await anglerLink.count()) === 0) {
      expect(bootedLocally, 'e2e/ci_seed.rb seeds an angler: none listed is a failure in CI').toBe(false);
      // test-off: a deployed environment may hold no other angler |
      // tracking: never skipped in the CI e2e job (the expectation above fails first)
      test.skip(true, 'No anglers in this environment.');
      return;
    }

    await anglerLink.click();
    await expect(page).toHaveURL(/\/profiles\/\d+/);

    const filter = page.locator("[aria-label='Filter profile by type']");
    await expect(filter).toBeVisible();
    for (const label of ['All', 'Posts', 'Spots', 'Catches']) {
      await expect(filter.getByText(label, { exact: true })).toBeVisible();
    }
  });

  // Trophy likes + the "View trophy" navigation fix live on the trophy case.
  test('trophy cards can be liked and View trophy opens the trophy page', async ({ page }) => {
    await page.goto('/trophies');
    await expect(page).not.toHaveURL(/sign_in/);

    const viewLink = page.getByRole('link', { name: /view trophy/i }).first();
    if ((await viewLink.count()) === 0) {
      expect(bootedLocally, 'e2e/ci_seed.rb seeds a trophy: none listed is a failure in CI').toBe(false);
      // test-off: a deployed environment may hold no trophy |
      // tracking: never skipped in the CI e2e job (the expectation above fails first)
      test.skip(true, 'No trophies seeded in this environment.');
      return;
    }

    // Every trophy card now renders a like button (shared/_like_button).
    await expect(page.locator('.m3-like-btn').first()).toBeVisible();

    // The fix: "View trophy" is a full navigation to /trophies/:id, not an
    // in-frame swap that scrolls to the comment thread.
    await viewLink.click();
    await expect(page).toHaveURL(/\/trophies\/\d+$/);
    await expect(page.locator('.m3-like-btn').first()).toBeVisible();
  });

  // S2F-090: the "How was it?" card on a member's spot page, behind
  // spot_bite_reports: on in the CI e2e job (test environment), off in
  // production until Scott widens it. Read-only: nothing is posted here (the
  // posting flow is the bite reports journey in e2e/journeys.spec.ts). Where
  // the card is absent, nothing of it may show; where present, it is complete.
  test('a public spot page offers How was it? when bite reports are on', async ({ page }) => {
    await page.goto('/spots?tab=public');
    await expect(page).not.toHaveURL(/sign_in/);

    const hrefs = await page.locator('a[href^="/spots/"]').evaluateAll((links) =>
      links.map((link) => link.getAttribute('href') ?? ''));
    const spotHref = hrefs.find((href) => /^\/spots\/\d+$/.test(href));
    // e2e/ci_seed.rb seeds a public spot, so CI always has one to open.
    expect(spotHref !== undefined || !bootedLocally, 'e2e/ci_seed.rb seeds a public spot: none listed is a failure in CI').toBe(true);
    if (spotHref === undefined) return;

    await page.goto(spotHref);
    const card = page.locator('#bite_reports');
    const present = (await card.count()) > 0;

    expect(present || !bootedLocally, 'the flag is on in the CI e2e job: no How was it? card is a failure there').toBe(true);

    if (!present) {
      await expect(page.getByText('How was it?')).toHaveCount(0);
      await expect(page.getByText('Your bite reports here')).toHaveCount(0);
      return;
    }

    await expect(card.getByText('How was it?')).toBeVisible();
    for (const label of ['Skunked (no bites)', 'Slow', 'Good', 'Hot']) {
      await expect(card.locator('.m3-bite-choice__label', { hasText: label })).toBeVisible();
    }
    await expect(card.getByText("Seen for 7 days by this spot's owners and anglers who follow you.")).toBeVisible();
    await expect(card.locator('[type="submit"]', { hasText: 'Post report' })).toBeVisible();
  });

  // S2F-112 (I-057): the fixed Mark Spot button must never cover the end of a
  // page. Scrolled to the very bottom, the page's content (page-container
  // minus its bottom padding) ends at or above the button's top edge, at
  // desktop width and at phone width (where the button rides above the
  // bottom nav). Read-only.
  test('the end of a Mark Spot page scrolls clear of the button, desktop and phone', async ({ page }) => {
    for (const viewport of [{ width: 1280, height: 720 }, { width: 412, height: 839 }]) {
      await page.setViewportSize(viewport);
      for (const path of ['/trophies', '/spots', '/catches']) {
        await page.goto(path);
        await expect(page).not.toHaveURL(/sign_in/);
        const fab = page.locator('.m3-fab--mark-spot');
        if ((await fab.count()) === 0) {
          expect(bootedLocally, 'the CI e2e smoke user can post: no Mark Spot button is a failure there').toBe(false);
          return;
        }
        await expect(fab).toBeVisible();
        await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
        await expect.poll(() => page.evaluate(() =>
          Math.ceil(window.scrollY + window.innerHeight) >= document.documentElement.scrollHeight - 1)).toBe(true);
        const contentBottom = await page.evaluate(() => {
          const container = document.querySelector('.page-container');
          if (container === null) throw new Error('no .page-container');
          const padding = parseFloat(getComputedStyle(container).paddingBottom);
          return container.getBoundingClientRect().bottom - padding;
        });
        const fabBox = await fab.boundingBox();
        if (fabBox === null) throw new Error(`the Mark Spot button has no box on ${path}`);
        expect(contentBottom, `${path} at ${viewport.width}px: the page ends above the Mark Spot button`)
          .toBeLessThanOrEqual(fabBox.y);
      }
    }
  });
});
