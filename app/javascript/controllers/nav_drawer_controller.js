import { Controller } from "@hotwired/stimulus"

// Drives the mobile navigation drawer: a slide-in panel + scrim shown below the
// `md` breakpoint. Desktop keeps the inline app-bar nav, so this only matters on
// phones/tablets. Closes on Escape, scrim click, link tap, and Turbo navigation.
export default class extends Controller {
  static targets = ["drawer", "scrim", "toggle"]

  connect() {
    this.closeOnNavigation = this.close.bind(this)
    this.onKeydown = (event) => { if (event.key === "Escape") this.close() }
    document.addEventListener("turbo:before-visit", this.closeOnNavigation)
    document.addEventListener("keydown", this.onKeydown)
  }

  disconnect() {
    document.removeEventListener("turbo:before-visit", this.closeOnNavigation)
    document.removeEventListener("keydown", this.onKeydown)
    this.unlockScroll()
  }

  open() {
    this.drawerTarget.classList.add("is-open")
    this.scrimTarget.hidden = false
    this.drawerTarget.setAttribute("aria-hidden", "false")
    this.drawerTarget.inert = false
    if (this.hasToggleTarget) this.toggleTarget.setAttribute("aria-expanded", "true")
    document.body.style.overflow = "hidden"
    // Move focus into the drawer for keyboard/screen-reader users.
    const firstLink = this.drawerTarget.querySelector("a, button, md-icon-button")
    if (firstLink) firstLink.focus()
  }

  close() {
    if (!this.drawerTarget.classList.contains("is-open")) return
    this.drawerTarget.classList.remove("is-open")
    this.scrimTarget.hidden = true
    this.drawerTarget.setAttribute("aria-hidden", "true")
    // Closed, the drawer is off screen: its links must not take keyboard focus.
    this.drawerTarget.inert = true
    if (this.hasToggleTarget) this.toggleTarget.setAttribute("aria-expanded", "false")
    this.unlockScroll()
  }

  unlockScroll() {
    document.body.style.overflow = ""
  }
}
