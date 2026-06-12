import { Controller } from "@hotwired/stimulus"

// Toggles the M3 dark theme. The pre-paint script in
// layouts/_theme_script.html.erb applies the saved choice before first paint.
export default class extends Controller {
  static targets = ["icon"];

  connect() {
    this.updateIcon();
  }

  toggle() {
    const dark = document.documentElement.dataset.theme === "dark";
    if (dark) {
      delete document.documentElement.dataset.theme;
      localStorage.setItem("theme", "light");
    } else {
      document.documentElement.dataset.theme = "dark";
      localStorage.setItem("theme", "dark");
    }
    this.updateIcon();
  }

  updateIcon() {
    if (!this.hasIconTarget) return;
    const dark = document.documentElement.dataset.theme === "dark";
    this.iconTarget.textContent = dark ? "light_mode" : "dark_mode";
  }
}
