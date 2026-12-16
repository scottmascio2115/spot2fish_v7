import { describe, it, expect, afterEach, vi } from "vitest"
import DismissibleController from "../../../app/javascript/controllers/dismissible_controller.js"
import { mount, teardown } from "../test_helper.js"

// The card, a close button, and the list focus should land on after the close.
const page = (focusTarget, feedAttrs = "") => `
  <main>
    <section id="card" data-controller="dismissible"${
      focusTarget === undefined ? "" : ` data-dismissible-focus-target-value="${focusTarget}"`
    }>
      <p>Welcome back!</p>
      <button type="button" aria-label="Dismiss welcome back" data-action="dismissible#close">x</button>
    </section>
    <div id="feed_items"${feedAttrs}><p id="sibling">The rest of the feed</p></div>
  </main>
`

const closeWithButton = (element) => {
  const button = element.querySelector("button")
  button.focus()
  expect(document.activeElement).toBe(button)
  button.click()
}

describe("dismissible_controller", () => {
  afterEach(teardown)

  it("close removes the controller element", async () => {
    const { element } = await mount("dismissible", DismissibleController, page())
    expect(document.getElementById("card")).toBe(element)

    element.querySelector("button").click()

    expect(document.getElementById("card")).toBeNull()
    expect(element.isConnected).toBe(false)
    expect(document.getElementById("sibling")).not.toBeNull()
  })

  it("close moves focus to the focus target", async () => {
    const { element } = await mount("dismissible", DismissibleController, page("#feed_items"))

    closeWithButton(element)

    expect(element.isConnected).toBe(false)
    expect(document.activeElement).toBe(document.getElementById("feed_items"))
  })

  // Visual (S2F-047): default focus() scrolled #feed_items to the viewport top,
  // under the sticky app bar. The list already sits where the card was.
  it("close focuses the target without scrolling the page", async () => {
    const { element } = await mount("dismissible", DismissibleController, page("#feed_items"))
    const feed = document.getElementById("feed_items")
    const focus = vi.spyOn(feed, "focus")

    closeWithButton(element)

    expect(focus).toHaveBeenCalledTimes(1)
    expect(focus).toHaveBeenCalledWith({ preventScroll: true })
    expect(document.activeElement).toBe(feed)
  })

  it("close adds tabindex -1 to a non-focusable target", async () => {
    const { element } = await mount("dismissible", DismissibleController, page("#feed_items"))
    expect(document.getElementById("feed_items").hasAttribute("tabindex")).toBe(false)

    closeWithButton(element)

    expect(document.getElementById("feed_items").getAttribute("tabindex")).toBe("-1")
  })

  it("close keeps an existing tabindex", async () => {
    const { element } = await mount("dismissible", DismissibleController, page("#feed_items", ' tabindex="0"'))

    closeWithButton(element)

    const feed = document.getElementById("feed_items")
    expect(feed.getAttribute("tabindex")).toBe("0")
    expect(document.activeElement).toBe(feed)
  })

  it("close without a focus target only removes the element", async () => {
    const { element } = await mount("dismissible", DismissibleController, page())

    closeWithButton(element)

    expect(element.isConnected).toBe(false)
    expect(document.getElementById("feed_items").hasAttribute("tabindex")).toBe(false)
    expect(document.activeElement).toBe(document.body)
  })

  // QA (S2F-047): through a click, Stimulus would swallow a throw, so call close()
  // directly; an empty value must not reach document.querySelector("").
  it("close without a focus target does not throw", async () => {
    const { element, controller } = await mount("dismissible", DismissibleController, page())

    expect(() => controller.close()).not.toThrow()

    expect(element.isConnected).toBe(false)
    expect(document.getElementById("feed_items").hasAttribute("tabindex")).toBe(false)
  })

  // QA (S2F-047): the selector is looked up in the document, first match wins.
  it("close focuses the first element matching the focus target", async () => {
    const html = page(".feed-list").replace('<div id="feed_items">', '<div id="feed_items" class="feed-list">') +
      '<div id="second" class="feed-list"></div>'
    const { element } = await mount("dismissible", DismissibleController, html)

    closeWithButton(element)

    expect(document.activeElement).toBe(document.getElementById("feed_items"))
    expect(document.getElementById("second").hasAttribute("tabindex")).toBe(false)
  })

  it("close with a missing target does not throw", async () => {
    const { element, controller } = await mount("dismissible", DismissibleController, page("#nowhere"))

    expect(() => controller.close()).not.toThrow()

    expect(element.isConnected).toBe(false)
    expect(document.getElementById("feed_items").hasAttribute("tabindex")).toBe(false)
    expect(document.activeElement).toBe(document.body)
  })
})
