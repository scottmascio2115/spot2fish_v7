import fs from 'node:fs';
import type { FullResult, Reporter, TestCase, TestResult } from '@playwright/test/reporter';

// Makes retries visible. A test that failed and then passed on a retry leaves
// the run green; this reporter says so where a reader will see it: a warning
// annotation on the run, a section in the job summary, and a line in the log.
// Only the test's name and attempt count are written, never the error text: on
// a run against a deployed app that text can hold its address, and summaries of
// a public repository are public. The failure itself is in the log, printed by
// the list reporter. Rules for retries: docs/test_reliability.md.
export default class RetryReporter implements Reporter {
  private retried = new Map<string, { title: string; attempts: number }>();

  onTestEnd(test: TestCase, result: TestResult): void {
    if (result.retry === 0 || result.status !== 'passed') return;
    const title = test.titlePath().filter(Boolean).join(' › ');
    this.retried.set(test.id, { title, attempts: result.retry + 1 });
  }

  onEnd(_result: FullResult): void {
    if (this.retried.size === 0) return;
    const rows = [...this.retried.values()];
    console.log(`\nRETRIED: ${rows.length} test(s) failed and then passed on a retry. A retry is not a pass:`);
    for (const row of rows) {
      console.log(`  ${row.title} (passed on attempt ${row.attempts})`);
      if (process.env.GITHUB_ACTIONS) {
        console.log(`::warning title=Test passed only on retry::${row.title} (passed on attempt ${row.attempts})`);
      }
    }
    const summary = process.env.GITHUB_STEP_SUMMARY;
    if (!summary) return;
    const lines = ['### Playwright: tests that passed only on a retry', '',
      ...rows.map((row) => `- ${row.title} (passed on attempt ${row.attempts})`), '',
      'Each of these is a flaky test or a real intermittent fault; the first failure is in the log. See docs/test_reliability.md.', ''];
    fs.appendFileSync(summary, `${lines.join('\n')}\n`);
  }
}
