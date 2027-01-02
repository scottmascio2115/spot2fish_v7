// Chromium for the feature videos. Cloud containers ship one at a fixed path,
// which the repo's own Playwright version doesn't look for.
import { existsSync } from "node:fs"
import { chromium } from "@playwright/test"

const CLOUD = "/opt/pw-browsers/chromium"

export const launch = () => chromium.launch(existsSync(CLOUD) ? { executablePath: CLOUD } : {})
