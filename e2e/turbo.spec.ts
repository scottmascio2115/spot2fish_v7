import { type Request } from '@playwright/test';
import { test, expect } from './guard';

// Read-only checks of the Turbo runtime in a full browser with a real pointer.
// Safe for the scheduled production smoke run: they only move the mouse and
// follow ordinary links. Deterministic coverage lives in
// spec/system/turbo_drive_spec.rb; this confirms the same against the served
// bundle (and, on the scheduled run, the deployed one).
test.describe('Turbo runtime', () => {
  // Turbo 8 fetches a link's page ~100ms after the pointer rests on it unless
  // the page opts out (app/views/layouts/_turbo_meta.html.erb).
  test('resting the pointer on links sends no request', async ({ page }) => {
    await page.goto('/feed');
    await expect(page).not.toHaveURL(/sign_in/);

    // A missing opt-out is a failure everywhere, deployed or not (the gate in
    // bin/post-deploy-check requires it too), and it fails here, before the
    // pointer goes anywhere near a link: with prefetch on, resting on the
    // Skipper link below would open a chat.
    const optOut = page.locator('meta[name="turbo-prefetch"]');
    await expect(optOut).toHaveAttribute('content', 'false');

    const documentRequests: string[] = [];
    // Only the app's own origin counts: a feed with video posts holds lazy
    // embeds, and one scrolling into view as the pointer moves fetches its
    // frame from the video host, which is no prefetch.
    const origin = new URL(page.url()).origin;
    const record = (request: Request) => {
      if (new URL(request.url()).origin !== origin) return;
      const purpose = request.headers()['x-sec-purpose'];
      if (purpose === 'prefetch' || request.resourceType() === 'document' || request.resourceType() === 'fetch') {
        documentRequests.push(`${request.method()} ${new URL(request.url()).pathname} ${purpose ?? ''}`.trim());
      }
    };
    page.on('request', record);

    for (const href of ['/ai/fishing_guide', '/spots', '/discover', '/profiles']) {
      await page.locator(`a[href="${href}"]:visible`).first().hover();
      await page.waitForTimeout(400); // sleep-ok: proving that nothing is sent needs a wait; Turbo's prefetch delay is 100ms
    }
    await page.locator("[aria-label='Filter feed by type'] a").nth(1).hover();
    await page.waitForTimeout(400); // sleep-ok: as above

    page.off('request', record);
    expect(documentRequests).toEqual([]);
    await expect(page).toHaveURL(/\/feed$/);

    // Control: with the opt-out removed from this page, the very same hover
    // does prefetch (one harmless GET), so the empty list above means something.
    await page.evaluate(() => document.querySelector('meta[name="turbo-prefetch"]')?.remove());
    const prefetch = page.waitForRequest((request) => request.headers()['x-sec-purpose'] === 'prefetch');
    await page.locator('a[href="/spots"]:visible').first().hover();
    expect(new URL((await prefetch).url()).pathname).toBe('/spots');
  });

  // Link clicks are Turbo visits (same document), and Back/Forward restore
  // from Turbo's snapshot cache with the page still interactive.
  test('navigates without full reloads and restores pages on back and forward', async ({ page }) => {
    await page.goto('/feed');
    await expect(page).not.toHaveURL(/sign_in/);
    await page.evaluate(() => { (window as unknown as { sameDocument: boolean }).sameDocument = true; });

    await page.locator('a[href="/spots"]:visible').first().click();
    await expect(page).toHaveURL(/\/spots$/);
    await expect(page.locator('#spinner')).not.toHaveClass(/show/);

    await page.goBack();
    await expect(page).toHaveURL(/\/feed$/);
    await expect(page.locator("[aria-label='Filter feed by type']")).toBeVisible();

    await page.goForward();
    await expect(page).toHaveURL(/\/spots$/);
    await expect(page.getByRole('link', { name: /new spot/i }).first()).toBeVisible();

    // Still the document we started in: every step above was a Turbo visit.
    expect(await page.evaluate(() => (window as unknown as { sameDocument?: boolean }).sameDocument)).toBe(true);
    await expect(page.locator('link[rel="stylesheet"][href*="application"]')).toHaveCount(1);
  });
});
