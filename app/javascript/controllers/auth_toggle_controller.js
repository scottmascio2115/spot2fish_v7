import { Controller } from "@hotwired/stimulus"

// Toggles the landing-page auth panel between the sign-up and log-in forms.
// Tab buttons call `show`; external buttons (top bar, final CTA) call
// `showSignup`/`showLogin` to switch and scroll the panel into view.
export default class extends Controller {
  static targets = ["tab", "panel", "card"]
  static values = {
    mode: { type: String, default: "signup" },
    scroll: { type: Boolean, default: false }
  }

  connect() {
    this.activate(this.modeValue)

    // When the page loads with errors / after a failed login, bring the panel
    // into view so mobile users aren't dropped at the top above the fold.
    if (this.scrollValue && this.hasCardTarget) {
      this.cardTarget.scrollIntoView({ behavior: "smooth", block: "center" })
    }
  }

  show(event) {
    this.activate(event.currentTarget.dataset.panel)
  }

  showSignup() {
    this.activate("signup", true)
  }

  showLogin() {
    this.activate("login", true)
  }

  activate(mode, scroll = false) {
    this.panelTargets.forEach((panel) => {
      panel.hidden = panel.dataset.panel !== mode
    })

    this.tabTargets.forEach((tab) => {
      const active = tab.dataset.panel === mode
      tab.classList.toggle("m3-auth-panel__tab--active", active)
      tab.setAttribute("aria-selected", active ? "true" : "false")
    })

    if (scroll && this.hasCardTarget) {
      this.cardTarget.scrollIntoView({ behavior: "smooth", block: "center" })
    }
  }
}
