import { Controller } from "@hotwired/stimulus"

// Submits the spots search/sort form. Typing in the search box submits on a
// short debounce; changing the sort dropdown submits immediately. The form
// targets the "spots" turbo-frame, so only the list updates.
export default class extends Controller {
  debouncedSubmit() {
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.submit(), 300)
  }

  submit() {
    this.element.requestSubmit()
  }
}
