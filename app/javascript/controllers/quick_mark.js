// Shared "Mark Spot" one-tap create helpers, used by both sides of the
// geolocation pair: the web geolocation_controller (browser prompt) and
// bridge/geolocation_controller (native CoreLocation via the iOS shell).
// Keeping the POST + failure dialog here means both platforms create quick
// spots and explain location failures the exact same way.

// Build and submit a real form so Turbo/Hotwire Native intercepts it and
// follows the server's redirect (a fetch would swallow the navigation).
export function submitQuickMark(url, latitude, longitude) {
  const form = document.createElement("form")
  form.method = "post"
  form.action = url
  form.hidden = true
  form.append(
    hiddenInput("authenticity_token", csrfToken()),
    hiddenInput("lat", latitude),
    hiddenInput("long", longitude)
  )
  document.body.appendChild(form)
  form.requestSubmit()
}

// Explicit, non-blocking failure: never auto-redirect, never silently no-op —
// the angler tapped Mark Spot on purpose. Always offers manual entry (the full
// New Spot form records a spot without device location) plus dismiss; pass
// onOpenSettings to add an "Open Settings" choice (iOS shell deep-link — the
// web has no equivalent, so its dialog omits the button).
export function showLocationError(message, { newSpotUrl, onOpenSettings } = {}) {
  const dialog = buildLocationDialog(message, { newSpotUrl, onOpenSettings })
  document.body.appendChild(dialog)

  if (typeof dialog.showModal === "function") {
    dialog.showModal()
  } else {
    dialog.setAttribute("open", "") // jsdom / very old browsers
  }

  return dialog
}

function buildLocationDialog(message, { newSpotUrl, onOpenSettings }) {
  const dialog = document.createElement("dialog")
  dialog.className = "m3-location-dialog"
  dialog.setAttribute("aria-label", "Location unavailable")

  const body = document.createElement("p")
  body.className = "m3-location-dialog__body"
  body.textContent = message

  const actions = document.createElement("div")
  actions.className = "m3-location-dialog__actions"

  const manual = dialogButton("manual", "Enter it manually", "m3-btn m3-btn--filled", () => {
    dialog.close()
    window.location.assign(newSpotUrl)
  })
  actions.append(manual)

  if (onOpenSettings) {
    const settings = dialogButton("settings", "Open Settings", "m3-btn m3-btn--tonal", () => {
      dialog.close()
      onOpenSettings()
    })
    actions.append(settings)
  }

  actions.append(dialogButton("cancel", "Not now", "m3-btn m3-btn--text", () => dialog.close()))
  dialog.append(body, actions)

  dialog.addEventListener("click", (event) => {
    if (event.target === dialog) dialog.close() // backdrop dismiss
  })
  dialog.addEventListener("close", () => dialog.remove())

  return dialog
}

function dialogButton(role, label, className, onClick) {
  const button = document.createElement("button")
  button.type = "button"
  button.className = className
  button.dataset.role = role
  button.textContent = label
  button.addEventListener("click", onClick)
  return button
}

function hiddenInput(name, value) {
  const input = document.createElement("input")
  input.type = "hidden"
  input.name = name
  input.value = value
  return input
}

function csrfToken() {
  return document.querySelector("meta[name='csrf-token']")?.content
}
