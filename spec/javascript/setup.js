// Vitest/jsdom global setup. jsdom implements no layout engine, so methods like
// scrollIntoView are absent. Controllers that call them (e.g. combobox keyboard
// navigation) would otherwise throw, surfacing as unhandled errors in the run.
// Stub them as no-ops.
if (!Element.prototype.scrollIntoView) {
  Element.prototype.scrollIntoView = () => {}
}
