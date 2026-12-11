import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import SuggestionController from "../../../app/javascript/controllers/suggestion_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `
  <input id="prompt-input" />
  <form id="new-message-form"></form>
  <button data-controller="suggestion" data-action="click->suggestion#send"
          data-prompt="Best lure for murky water?">chip</button>
`

describe("suggestion_controller", () => {
  let element, input, form

  beforeEach(async () => {
    ({ element } = await mount("suggestion", SuggestionController, HTML))
    input = document.getElementById("prompt-input")
    form = document.getElementById("new-message-form")
    form.requestSubmit = vi.fn()
  })

  afterEach(teardown)

  it("fills the prompt field with the chip's prompt and submits", () => {
    element.click()

    expect(input.value).toBe("Best lure for murky water?")
    expect(form.requestSubmit).toHaveBeenCalledTimes(1)
  })
})

describe("suggestion_controller outside the chat form", () => {
  afterEach(teardown)

  it("does not fill the prompt when there is no form to submit it", async () => {
    const { element } = await mount("suggestion", SuggestionController, HTML)
    document.getElementById("new-message-form").remove()

    element.click()

    expect(document.getElementById("prompt-input").value).toBe("")
  })

  it("does not submit an empty question when the prompt field is missing", async () => {
    const { element } = await mount("suggestion", SuggestionController, HTML)
    const form = document.getElementById("new-message-form")
    form.requestSubmit = vi.fn()
    document.getElementById("prompt-input").remove()

    element.click()

    expect(form.requestSubmit).not.toHaveBeenCalled()
  })
})
