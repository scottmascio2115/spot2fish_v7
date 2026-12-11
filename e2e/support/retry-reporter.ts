import fs from 'node:fs';
import type { FullResult, Reporter, TestCase, TestResult } from '@playwright/test/reporter';

// Makes retries visible. A test that failed and then passed on a retry leaves
// the run green; this reporter says so where a reader will see it: a warning
// annotation on the run, a section in the job summary, and a line in the log.
// Rules for retries: docs/test_reliability.md.
export default class RetryReporter implements Reporter {
  private retried = new Map<string, { title: string; attempts: number; firstError: string }>();

  onTestEnd(test: TestCase, result: TestResult): void {
    if (result.retry === 0 || result.status !== 'passed') return;
    const first = test.results[0];
    const firstError = (first?.error?.message ?? 'no error message').split('\n')[0];
    const title = test.titlePath().filter(Boolean).join(' › ');
    this.retried.set(test.id, { title, attempts: result.retry + 1, firstError });
  }

  onEnd(_result: FullResult): void {
    if (this.retried.size === 0) return;
    const rows = [...this.retried.values()];
    console.log(`\nRETRIED: ${rows.length} test(s) failed and then passed on a retry. A retry is not a pass:`);
    for (const row of rows) {
      console.log(`  ${row.title} (attempt ${row.attempts}); first failure: ${row.firstError}`);
      if (process.env.GITHUB_ACTIONS) {
        console.log(`::warning title=Test passed only on retry::${row.title} (first failure: ${row.firstError})`);
      }
    }
    const summary = process.env.GITHUB_STEP_SUMMARY;
    if (!summary) return;
    const lines = ['### Playwright: tests that passed only on a retry', '',
      ...rows.map((row) => `- ${row.title} (attempt ${row.attempts}); first failure: \`${row.firstError}\``), '',
      'Each of these is a flaky test or a real intermittent fault: see docs/test_reliability.md.', ''];
    fs.appendFileSync(summary, `${lines.join('\n')}\n`);
  }
}
