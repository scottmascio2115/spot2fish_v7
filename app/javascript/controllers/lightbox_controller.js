import { Controller } from "@hotwired/stimulus"

// Click (or press Enter on) a zoomable image to view it full-screen. Lives on
// <body>; images opt in via the `zoomable_image_tag` helper, which wires
// data-action="click->lightbox#open". A native <dialog> gives us Esc-to-close,
// backdrop, focus trapping and background inerting for free.
export default class extends Controller {
  open(event) {
    const img = event.currentTarget
    // Prefer an explicit full-size source; fall back to whatever the <img> shows.
    const src = img.dataset.lightboxSrc || img.currentSrc || img.src
    if (!src) return

    event.preventDefault()
    this.dialog = this.buildDialog(src, img.alt || "")
    document.body.appendChild(this.dialog)

    if (typeof this.dialog.showModal === "function") {
      this.dialog.showModal()
    } else {
      this.dialog.setAttribute("open", "") // jsdom / very old browsers
    }
  }

  buildDialog(src, alt) {
    const dialog = document.createElement("dialog")
    dialog.className = "m3-lightbox"
    dialog.setAttribute("aria-label", alt || "Image preview")

    const close = document.createElement("button")
    close.type = "button"
    close.className = "m3-lightbox__close"
    close.setAttribute("aria-label", "Close image")
    close.innerHTML = "&times;"

    const image = document.createElement("img")
    image.className = "m3-lightbox__img"
    image.src = src
    image.alt = alt

    dialog.append(close, image)

    // Close on the button, on a backdrop click (target is the dialog itself,
    // never the image), and on native cancel/close. Remove the node when done.
    close.addEventListener("click", () => dialog.close())
    dialog.addEventListener("click", (event) => {
      if (event.target === dialog) dialog.close()
    })
    dialog.addEventListener("close", () => dialog.remove())

    return dialog
  }
}
