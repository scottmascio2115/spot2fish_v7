import { Controller } from "@hotwired/stimulus"

// Removes its element when a button inside it calls `close`
// (data-action="dismissible#close"). Purely client-side: nothing is requested
// or stored, so the element comes back only if the server renders it again.
export default class extends Controller {
  close() {
    this.element.remove()
  }
}
