import { Controller } from "@hotwired/stimulus"

// Shows a thumbnail and filename for the image chosen in the composer's photo
// picker, so the angler can see a photo is attached before posting. Mirrors the
// lightweight pattern used by visibility_controller.
export default class extends Controller {
  static targets = ["input", "preview", "image", "name", "body"]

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
    this.imageTarget.src = this.url
    this.nameTarget.textContent = file.name
    this.previewTarget.hidden = false
  }

  clear() {
    this.revoke()
    this.imageTarget.removeAttribute("src")
    this.nameTarget.textContent = ""
    this.previewTarget.hidden = true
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
