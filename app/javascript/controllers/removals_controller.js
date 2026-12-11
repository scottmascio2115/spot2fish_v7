import { Controller } from "@hotwired/stimulus"

// Auto-dismisses a flash snackbar. The countdown only runs while the visitor
// can actually see the message: it waits for the page to finish loading (a full
// page load can sit on slow external embeds long after the flash renders) and
// for the tab to be visible. Turbo visits and Turbo-stream inserts happen on an
// already-loaded document, so they start counting straight away.
const MIN_DELAY = 5000; // every message stays readable for at least this long
const MAX_DELAY = 10000;
const MS_PER_CHARACTER = 60; // longer messages earn more reading time

export default class extends Controller {
  static targets = ["element"];

  connect() {
    this.start = this.start.bind(this);
    this.visibilityChanged = this.visibilityChanged.bind(this);
    this.remove = this.remove.bind(this);

    document.addEventListener("visibilitychange", this.visibilityChanged);
    if (document.readyState === "complete") {
      this.start();
    } else {
      window.addEventListener("load", this.start);
    }
  }

  disconnect() {
    this.stop();
    window.removeEventListener("load", this.start);
    document.removeEventListener("visibilitychange", this.visibilityChanged);
    this.element.removeEventListener("transitionend", this.remove);
  }

  // Milliseconds the message stays up once it is readable. Errors use the same
  // rule as notices, so they are never dismissed faster.
  get delay() {
    const length = this.element.textContent.trim().length;
    return Math.min(MAX_DELAY, Math.max(MIN_DELAY, length * MS_PER_CHARACTER));
  }

  start() {
    if (this.timeout || this.fading) return;
    if (document.readyState !== "complete" || document.visibilityState !== "visible") return;

    this.timeout = setTimeout(() => this.fadeOut(), this.delay);
  }

  stop() {
    clearTimeout(this.timeout);
    this.timeout = null;
  }

  // Time spent in a background tab doesn't count: restart the countdown when
  // the visitor comes back.
  visibilityChanged() {
    if (document.visibilityState === "visible") {
      this.start();
    } else {
      this.stop();
    }
  }

  fadeOut() {
    this.timeout = null;
    this.fading = true;
    this.element.classList.add("fade");
    this.element.addEventListener("transitionend", this.remove);
  }

  remove() {
    this.element.remove();
  }
}
