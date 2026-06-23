import { Application } from "@hotwired/stimulus"

// Mounts a single Stimulus controller against an HTML fixture and waits for it
// to connect. Returns the application, the controller element, and the live
// controller instance so specs can call methods or dispatch events.
let current

export async function mount(identifier, controllerClass, html) {
  if (current) current.stop()
  document.body.innerHTML = html

  const app = Application.start()
  app.register(identifier, controllerClass)
  await flush()

  const element = document.querySelector(`[data-controller~="${identifier}"]`)
  const controller = app.getControllerForElementAndIdentifier(element, identifier)
  current = app
  return { app, element, controller }
}

export function teardown() {
  if (current) {
    current.stop()
    current = null
  }
  document.body.innerHTML = ""
}

// Lets Stimulus's MutationObserver-driven connect/disconnect run. Uses
// microtasks (not setTimeout) so it still resolves under vi.useFakeTimers().
export async function flush() {
  await Promise.resolve()
  await Promise.resolve()
}
