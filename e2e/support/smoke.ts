import { type APIRequestContext, type Page } from '@playwright/test';
import { randomBytes } from 'node:crypto';
import path from 'node:path';

// Shared by the smoke specs (e2e/auth.setup.ts, e2e/smoke.spec.ts). Form
// helpers come from ./journey; this file holds what is specific to running as
// the smoke accounts.

export const AUTH_FILE = path.join(__dirname, '..', '.auth', 'user.json');

export const smokeAccount = () => ({
  email: process.env.SMOKE_TEST_EMAIL as string,
  password: process.env.SMOKE_TEST_PASSWORD as string,
});

// An app booted on this machine (the CI `e2e` job), as opposed to a deployed one.
export const bootedLocally = /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?\/?$/.test(process.env.SMOKE_BASE_URL ?? '');

// A fresh address on the pattern the server reserves for the suite's throwaway
// sign-up accounts (lib/smoke_gate.rb): `.invalid` can never receive mail.
export const signupAddress = () => `smoke-signup-${randomBytes(8).toString('hex')}@spot2fish-smoke.invalid`;

// The token-authenticated hooks for those accounts (SmokeSignupsController).
// Called straight from Node, never from a page, so the token is not in any
// browser context.
const tokenHeader = () => ({ 'X-Smoke-Test-Token': process.env.SMOKE_TEST_TOKEN as string });

export async function confirmSignup(request: APIRequestContext, email: string): Promise<number> {
  const response = await request.post('/smoke_test/signups/confirm', { headers: tokenHeader(), form: { email } });
  return response.status();
}

// Deletes one throwaway sign-up account (a run removes its own), or with no
// address the ones a crashed run left behind: only accounts older than any
// run still in progress, so two runs at once never delete each other's.
// Returns how many were removed.
export async function sweepSignups(request: APIRequestContext, email?: string): Promise<number> {
  const response = await request.delete('/smoke_test/signups', { headers: tokenHeader(), params: email ? { email } : undefined });
  if (response.status() !== 200) throw new Error(`Sweeping sign-up smoke accounts answered ${response.status()}.`);
  return ((await response.json()) as { removed: number }).removed;
}

// Where a refused sign-in or a signed-out visit ends up: a page offering the
// sign-in form, and not a member page.
export async function onSignIn(page: Page): Promise<boolean> {
  const memberPage = /^\/(feed|discover|spots|catches|trophies|profiles|me|ai)(\/|$)/.test(new URL(page.url()).pathname);
  return !memberPage && (await page.locator('form[action="/users/sign_in"]').count()) > 0;
}
