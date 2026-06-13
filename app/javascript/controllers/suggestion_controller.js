import { Controller } from "@hotwired/stimulus"

// Starter-question chips on the Skipper chat: clicking one fills the
// prompt field and submits the form.
export default class extends Controller {
  send(event) {
    const input = document.getElementById("prompt-input");
    const form = document.getElementById("new-message-form");
    if (!input || !form) return;
    input.value = event.currentTarget.dataset.prompt;
    form.requestSubmit();
  }
}
