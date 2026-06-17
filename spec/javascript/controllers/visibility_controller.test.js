import { describe, it, expect, afterEach, beforeEach } from "vitest"
import VisibilityController from "../../../app/javascript/controllers/visibility_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `
  <form data-controller="visibility">
    <select data-visibility-target="select" data-action="change->visibility#toggle">
      <option value="private">Private</option>
      <option value="shared">Shared</option>
    </select>
    <div data-visibility-target="shareList">checkboxes</div>
  </form>
`

describe("visibility_controller", () => {
  let element, select, shareList

  beforeEach(async () => {
    ({ element } = await mount("visibility", VisibilityController, HTML))
    select = element.querySelector("[data-visibility-target='select']")
    shareList = element.querySelector("[data-visibility-target='shareList']")
  })

  afterEach(teardown)

  it("hides the share list when visibility is not shared (on connect)", () => {
    expect(shareList.hidden).toBe(true)
  })

  it("reveals the share list when switched to shared", () => {
    select.value = "shared"
    select.dispatchEvent(new Event("change"))

    expect(shareList.hidden).toBe(false)
  })

  it("hides it again when switched away from shared", () => {
    select.value = "shared"
    select.dispatchEvent(new Event("change"))
    select.value = "private"
    select.dispatchEvent(new Event("change"))

    expect(shareList.hidden).toBe(true)
  })
})
