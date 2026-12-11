import { test, expect } from '@playwright/test';
import { bootedLocally } from './support/target';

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
});
