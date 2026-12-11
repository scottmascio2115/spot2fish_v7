import { defineConfig } from "vitest/config"

export default defineConfig({
  test: {
    // Stimulus controllers manipulate the DOM, so run specs in a browser-like env.
    environment: "jsdom",
    include: ["spec/javascript/**/*.test.js"],
    setupFiles: ["spec/javascript/setup.js"],
    globals: true,
    // Coverage is measured only when asked for (`yarn test:coverage`, which is
    // what CI runs); plain `yarn test` stays fast and never checks the floor.
    coverage: {
      provider: "v8",
      // Every file the app ships, including ones no test imports (those count
      // as 0%, they are not left out).
      include: ["app/javascript/**/*.js"],
      // `json` writes coverage-final.json: per-line and per-branch hits, which
      // bin/changed-lines-coverage reads to gate the lines a change touches.
      reporter: ["text", "json-summary", "json"],
      reportsDirectory: "coverage/js",
      // The floor: `yarn test:coverage` fails below these percentages. They are
      // raised when coverage goes up, never lowered (.claude/skills/test/SKILL.md).
      // Result when last raised: 100% of lines, 98.96% of branches.
      thresholds: { lines: 99.5, branches: 98.5 },
    },
  },
})
