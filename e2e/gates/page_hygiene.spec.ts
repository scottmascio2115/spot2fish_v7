import { test, expect, type Page } from '@playwright/test';
import { ROLES, openAs, pagesFor, seedWorld, visit } from '../support/gates';

// Asset hygiene on every page the journeys visit, at both viewports:
//
//   icons    every Material Symbols icon renders as a glyph. The icon font is a
//            subset (app/assets/fonts); an icon it lacks shows as its name in
//            text ("add_circle"), which is far wider than the one-em glyph box.
//   images   every <img> reserves its box before it loads (width and height
//            attributes, or a fixed CSS size), so nothing shifts as it arrives;
//            and an image that starts below the fold is loading="lazy".
type Problem = { kind: string; element: string };

async function problems(page: Page): Promise<Problem[]> {
  return page.evaluate(() => {
    const found: { kind: string; element: string }[] = [];
    const describe = (element: Element) => element.outerHTML.replace(/\s+/g, ' ').slice(0, 160);
    const shown = (element: Element) => element.getClientRects().length > 0;

    for (const icon of document.querySelectorAll<HTMLElement>('.material-symbols-outlined, md-icon')) {
      if (!shown(icon) || !icon.textContent?.trim()) continue;
      const range = document.createRange();
      range.selectNodeContents(icon);
      const size = parseFloat(getComputedStyle(icon).fontSize);
      if (range.getBoundingClientRect().width > size * 1.5) found.push({ kind: 'icon rendered as text', element: describe(icon) });
    }

    for (const image of document.querySelectorAll('img')) {
      if (!shown(image)) continue;
      const style = getComputedStyle(image);
      const fixed = (value: string) => /^\d+(\.\d+)?px$/.test(value);
      const sizedByAttributes = image.hasAttribute('width') && image.hasAttribute('height');
      // An inline style or a stylesheet rule that fixes both sides also reserves the box.
      const probe = image.cloneNode() as HTMLImageElement;
      probe.removeAttribute('src');
      probe.removeAttribute('srcset');
      probe.style.visibility = 'hidden';
      image.after(probe);
      const probeStyle = getComputedStyle(probe);
      const sizedByCss = fixed(probeStyle.width) && fixed(probeStyle.height)
        && parseFloat(probeStyle.width) > 0 && parseFloat(probeStyle.height) > 0;
      probe.remove();
      if (!sizedByAttributes && !sizedByCss) found.push({ kind: 'image without reserved dimensions', element: describe(image) });

      // Map tiles are not page images: Leaflet creates them itself, and
      // map_controller.js only draws a map once it nears the viewport. How
      // far ahead "near" reaches depends on the viewport, so a tile can sit
      // past the 1.5-screen line here; the lazy rule is for images in the markup.
      if (image.classList.contains('leaflet-tile')) continue;

      const top = image.getBoundingClientRect().top + window.scrollY;
      if (top > window.innerHeight * 1.5 && image.loading !== 'lazy' && style.display !== 'none') {
        found.push({ kind: 'below-the-fold image not lazy', element: describe(image) });
      }
    }
    return found;
  });
}

test.describe.configure({ mode: 'parallel' });

for (const role of ROLES) {
  test(`${role} pages: icons are glyphs, images reserve space and load lazily`, async ({ browser }, testInfo) => {
    test.setTimeout(300_000);
    const world = await seedWorld(browser, testInfo);
    const page = await openAs(browser, role, world);

    for (const { name, path } of pagesFor(role, world)) {
      await visit(page, path);
      expect.soft(await problems(page), `${name} (${path})`).toEqual([]);
    }
    await page.context().close();
  });
}
