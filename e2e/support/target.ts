// What the suite is pointed at. The CI `e2e` job boots the app on the runner
// (localhost) and seeds it; the scheduled smoke run targets whatever is
// deployed, which can trail main and holds whatever data it holds.
//
// Against the app booted in CI a missing page element or missing seed data is
// a failure, never a skip, and no test is retried.
export const bootedLocally = /\/\/(127\.0\.0\.1|localhost)[:/]/.test(`${process.env.SMOKE_BASE_URL ?? ''}/`);
