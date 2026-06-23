import { defineConfig } from "vitest/config"

export default defineConfig({
  test: {
    // Stimulus controllers manipulate the DOM, so run specs in a browser-like env.
    environment: "jsdom",
    include: ["spec/javascript/**/*.test.js"],
    setupFiles: ["spec/javascript/setup.js"],
    globals: true,
  },
})
