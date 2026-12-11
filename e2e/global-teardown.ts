import fs from 'node:fs';
import path from 'node:path';

// The only thing a run creates is the signed-in session saved by
// global-setup.ts. Sessions live in the cookie (there is no server-side row to
// delete), so removing the saved cookie file is the whole cleanup: nothing that
// can act as the smoke account outlives the run, pass or fail.
export default async function globalTeardown() {
  fs.rmSync(path.join(__dirname, '.auth'), { recursive: true, force: true });
}
