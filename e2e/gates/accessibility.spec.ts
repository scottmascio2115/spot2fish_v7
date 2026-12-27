import { test, expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import fs from 'node:fs';
import { ROLES, openAs, pagesFor, seedWorld, visit, type World } from '../support/gates';

// Accessibility gate: axe-core on every page the journeys visit, at both
// viewports (the two `gates-*` projects) and in both themes. A violation axe
// rates serious or critical fails the build.
//
// A violation that genuinely cannot be fixed yet is excluded here, one rule on
// one element, with the reason. Nothing is excluded page-wide.
const EXCLUSIONS: { rule: string; selector: string; reason: string }[] = [];

type Finding = { rule: string; impact: string; help: string; targets: string[] };

async function seriousViolations(page: Page): Promise<Finding[]> {
  const results = await new AxeBuilder({ page }).analyze();
  const findings: Finding[] = [];
  for (const violation of results.violations) {
    if (violation.impact !== 'serious' && violation.impact !== 'critical') continue;
    const excluded = EXCLUSIONS.filter(({ rule }) => rule === violation.id).map(({ selector }) => selector);
    const targets: string[] = [];
    for (const node of violation.nodes) {
      const target = node.target.join(' ');
      const skip = excluded.length > 0 && await page.evaluate(([css, selectors]) => {
        const element = document.querySelector(css as string);
        return (selectors as string[]).some((selector) => element?.closest(selector));
      }, [target, excluded] as const).catch(() => false);
      if (!skip) targets.push(`${target}  ${node.failureSummary?.split('\n')[1]?.trim() ?? ''}`);
    }
    if (targets.length) findings.push({ rule: violation.id, impact: violation.impact, help: violation.help, targets });
  }
  return findings;
}

test.describe.configure({ mode: 'parallel' });

for (const theme of ['light', 'dark'] as const) {
  for (const role of ROLES) {
    test(`${role} pages have no serious accessibility violations (${theme} theme)`, async ({ browser }, testInfo) => {
      test.setTimeout(300_000);
      const world: World = await seedWorld(browser, testInfo);
      const page = await openAs(browser, role, world, theme);
      const report: Record<string, Finding[]> = {};

      for (const { name, path } of pagesFor(role, world)) {
        await visit(page, path);
        expect(await page.evaluate(() => document.documentElement.dataset.theme === 'dark'), `${theme} theme applied`)
          .toBe(theme === 'dark');
        const findings = await seriousViolations(page);
        if (findings.length) report[`${name} (${path})`] = findings;
        expect.soft(findings, `${name} (${path}), ${theme} theme`).toEqual([]);
      }
      // The whole list in one file (uploaded with the Playwright report on failure).
      if (Object.keys(report).length) {
        const file = testInfo.outputPath('accessibility-findings.json');
        fs.writeFileSync(file, JSON.stringify(report, null, 2));
        await testInfo.attach('accessibility-findings.json', { path: file, contentType: 'application/json' });
      }
      await page.context().close();
    });
  }
}
