import { Controller } from "@hotwired/stimulus"

// Shared photo-upload UX for the composer, catch form, and avatar editor:
//  - on select, shows a thumbnail + filename and a "ready to save" prompt so the
//    angler can see a photo is attached before submitting;
//  - on submit (turbo:submit-start), swaps the submit button into a disabled
//    spinner state until the upload/processing response returns (turbo:submit-end),
//    which also prevents double submits.
// Mirrors the lightweight pattern used by visibility_controller.
export default class extends Controller {
  static targets = ["input", "preview", "image", "name", "submit", "body"]

  // Abandon a half-written post: clear the text, the chosen photo, and its preview.
  reset() {
    if (this.hasBodyTarget) this.bodyTarget.value = ""
    this.inputTarget.value = ""
    this.clear()
  }

  preview() {
    const file = this.inputTarget.files[0]
    if (!file) {
      this.clear()
      return
    }

    this.revoke()
    this.url = URL.createObjectURL(file)
    if (this.hasImageTarget) this.imageTarget.src = this.url
    if (this.hasNameTarget) this.nameTarget.textContent = file.name
    if (this.hasPreviewTarget) this.previewTarget.hidden = false
  }

  clear() {
    this.revoke()
    if (this.hasImageTarget) this.imageTarget.removeAttribute("src")
    if (this.hasNameTarget) this.nameTarget.textContent = ""
    if (this.hasPreviewTarget) this.previewTarget.hidden = true
  }

  // turbo:submit-start — show a spinner on the submit button and disable it.
  submitStart() {
    if (!this.hasSubmitTarget) return
    this.submitLabel = this.submitTarget.innerHTML
    this.submitTarget.setAttribute("disabled", "")
    this.submitTarget.innerHTML =
      '<md-circular-progress indeterminate slot="icon"></md-circular-progress> Saving…'
  }

  // turbo:submit-end — restore the button when we stay on the page (e.g. the
  // server re-rendered with validation errors). On success we navigate away, so
  // this simply no-ops.
  submitEnd() {
    if (!this.hasSubmitTarget || this.submitLabel == null) return
    this.submitTarget.innerHTML = this.submitLabel
    this.submitTarget.removeAttribute("disabled")
    this.submitLabel = null
  }

  revoke() {
    if (this.url) {
      URL.revokeObjectURL(this.url)
      this.url = null
    }
  }

  disconnect() {
    this.revoke()
  }
}
