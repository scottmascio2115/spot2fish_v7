import { describe, it, expect, afterEach, beforeEach } from "vitest"
import DismissibleController from "../../../app/javascript/controllers/dismissible_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `
  <main>
    <div id="card" data-controller="dismissible">
      <p>Welcome back!</p>
      <button type="button" aria-label="Dismiss welcome back" data-action="dismissible#close">x</button>
    </div>
    <p id="sibling">The rest of the feed</p>
  </main>
`

describe("dismissible_controller", () => {
  let element

  beforeEach(async () => {
    ;({ element } = await mount("dismissible", DismissibleController, HTML))
  })

  afterEach(teardown)

  it("close removes the controller element", () => {
    expect(document.getElementById("card")).toBe(element)

    element.querySelector("button").click()

    expect(document.getElementById("card")).toBeNull()
    expect(element.isConnected).toBe(false)
    expect(document.getElementById("sibling")).not.toBeNull()
  })
})
