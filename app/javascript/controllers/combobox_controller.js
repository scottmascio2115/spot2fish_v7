import { Controller } from "@hotwired/stimulus"

// A type-to-filter species/option picker. Wraps a hidden field (the real value),
// a visible <md-outlined-text-field> search box, and a <ul role="listbox"> of
// options. Typing filters the options; clicking or pressing Enter on one writes
// its id into the hidden field. Mirrors the lightweight Stimulus style used by
// spot-search / visibility.
export default class extends Controller {
  static targets = ["input", "value", "list"]

  connect() {
    this.activeIndex = -1
    // Show the current selection's label (covers the edit form) if the text
    // field wasn't already server-rendered with it.
    if (this.valueTarget.value && !this.inputTarget.value) {
      const selected = this.options.find((o) => o.dataset.value === this.valueTarget.value)
      if (selected) this.inputTarget.value = selected.dataset.label
    }
    this.onDocClick = (e) => { if (!this.element.contains(e.target)) this.close() }
    document.addEventListener("click", this.onDocClick)
  }

  disconnect() {
    document.removeEventListener("click", this.onDocClick)
  }

  get options() {
    return Array.from(this.listTarget.querySelectorAll("[role='option']"))
  }

  get visibleOptions() {
    return this.options.filter((o) => !o.hidden)
  }

  filter() {
    const query = this.inputTarget.value.trim().toLowerCase()
    this.options.forEach((o) => {
      o.hidden = query !== "" && !o.dataset.label.toLowerCase().includes(query)
    })
    this.hideEmptyGroups()
    this.open()
    this.setActive(-1)
  }

  // A group heading ("Your usual", S2F-100) shows only while one of its
  // options, up to the next heading, is still shown.
  hideEmptyGroups() {
    this.listTarget.querySelectorAll(".m3-combobox__group").forEach((heading) => {
      let shown = false
      for (let item = heading.nextElementSibling; item && !item.matches(".m3-combobox__group"); item = item.nextElementSibling) {
        shown = shown || !item.hidden
      }
      heading.hidden = !shown
    })
  }

  open() {
    this.listTarget.hidden = false
    this.inputTarget.setAttribute("aria-expanded", "true")
  }

  close() {
    this.listTarget.hidden = true
    this.inputTarget.setAttribute("aria-expanded", "false")
    this.setActive(-1)
  }

  select(event) {
    this.commit(event.currentTarget)
  }

  commit(option) {
    if (!option) return
    this.valueTarget.value = option.dataset.value
    this.inputTarget.value = option.dataset.label
    this.options.forEach((o) => {
      const isSelected = o === option
      o.classList.toggle("is-selected", isSelected)
      o.setAttribute("aria-selected", String(isSelected))
    })
    this.close()
    this.valueTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }

  // The attribute too, for the copy of the page that Turbo shows after Back.
  clear() {
    this.inputTarget.value = ""
    this.inputTarget.setAttribute("value", "")
    this.filter() // offers every option again
    this.commit({ dataset: { value: "", label: "" } })
  }

  navigate(event) {
    switch (event.key) {
      case "ArrowDown":
        event.preventDefault()
        this.open()
        this.move(1)
        break
      case "ArrowUp":
        event.preventDefault()
        this.move(-1)
        break
      case "Enter": {
        const active = this.visibleOptions[this.activeIndex]
        if (active) {
          event.preventDefault()
          this.commit(active)
        }
        break
      }
      case "Escape":
        this.close()
        break
    }
  }

  move(delta) {
    const options = this.visibleOptions
    if (options.length === 0) return
    // Nothing highlighted yet (-1): ArrowUp starts from the last option, the
    // same way ArrowDown starts from the first.
    const from = this.activeIndex < 0 && delta < 0 ? 0 : this.activeIndex
    const next = (from + delta + options.length) % options.length
    this.setActive(next)
  }

  setActive(index) {
    this.visibleOptions.forEach((o, i) => o.classList.toggle("is-active", i === index))
    this.activeIndex = index
    const active = this.visibleOptions[index]
    if (active) {
      active.scrollIntoView({ block: "nearest" })
      this.inputTarget.setAttribute("aria-activedescendant", active.id || "")
    } else {
      this.inputTarget.removeAttribute("aria-activedescendant")
    }
  }
}
