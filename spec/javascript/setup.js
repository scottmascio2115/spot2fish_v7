// Vitest/jsdom global setup. jsdom implements no layout engine, so methods like
// scrollIntoView are absent. Controllers that call them (e.g. combobox keyboard
// navigation) would otherwise throw, surfacing as unhandled errors in the run.
// Stub them as no-ops.
if (!Element.prototype.scrollIntoView) {
  Element.prototype.scrollIntoView = () => {}
}

// Node 25+ defines its own `localStorage` global (undefined unless started with
// --localstorage-file). Vitest's jsdom environment won't overwrite a global
// that already exists, so jsdom's working Storage never lands on globalThis.
// Point the global at jsdom's implementation.
if (globalThis.jsdom && !globalThis.localStorage) {
  Object.defineProperty(globalThis, "localStorage", {
    value: globalThis.jsdom.window.localStorage,
    configurable: true,
    writable: true,
  })
}
