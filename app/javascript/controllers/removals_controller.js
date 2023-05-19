import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["element"];

  connect() {
    this.fadeOut();
  }

  fadeOut() {
    setTimeout(() => {
      this.element.classList.add("fade");
      this.element.addEventListener("transitionend", () => {
        this.element.remove();
      });
    }, 1500); // Adjust the time (in milliseconds) for the desired fade-out duration
  }
}
