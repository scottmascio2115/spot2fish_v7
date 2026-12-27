import { describe, it, expect, afterEach, vi } from "vitest"
import BlogListController from "../../../app/javascript/controllers/blog_list_controller.js"
import { mount, teardown } from "../test_helper.js"

const list = (current, result) => `
  <h2 id="posts" tabindex="-1" data-blog-list-result="${result}">All posts</h2>
  <form><input type="search"></form>
  <nav class="blog-sort" aria-label="Sort posts">
    ${["Newest", "Oldest"].map((name) => `<a href="#" ${name === current ? 'aria-current="true"' : ""}>${name}</a>`).join("")}
  </nav>`

const page = `
  <div data-controller="blog-list"
    data-action="turbo:before-frame-render->blog-list#remember turbo:frame-load->blog-list#restore">
    <p role="status" data-blog-list-target="status"></p>
    <div id="frame">${list("Newest", "5 posts, sorted by Newest")}</div>
  </div>
  <button id="outside">Outside</button>`

const swap = (html) => {
  const frame = document.getElementById("frame")
  frame.dispatchEvent(new Event("turbo:before-frame-render", { bubbles: true }))
  frame.innerHTML = html
  frame.dispatchEvent(new Event("turbo:frame-load", { bubbles: true }))
}

describe("blog_list_controller", () => {
  afterEach(teardown)

  it("puts the focus on the chosen link and reads the result out", async () => {
    await mount("blog-list", BlogListController, page)
    document.querySelectorAll("nav a")[1].focus()
    swap(list("Oldest", "5 posts, sorted by Oldest"))

    expect(document.activeElement.textContent).toBe("Oldest")
    expect(document.querySelector("[role=status]").textContent).toBe("5 posts, sorted by Oldest")
  })

  it("puts the focus on the heading after a search", async () => {
    await mount("blog-list", BlogListController, page)
    document.querySelector("input").focus()
    swap(list("Newest", "1 post"))
    expect(document.activeElement.id).toBe("posts")
  })

  it("leaves focus outside the list alone", async () => {
    await mount("blog-list", BlogListController, page)
    document.getElementById("outside").focus()
    swap(list("Oldest", "5 posts"))
    expect(document.activeElement.id).toBe("outside")
  })

  it("sends the scroll event Turbo saves the position on", async () => {
    await mount("blog-list", BlogListController, page)
    const scrolled = vi.fn()
    window.addEventListener("scroll", scrolled, { once: true })
    swap(list("Oldest", "5 posts"))
    await new Promise((done) => requestAnimationFrame(done))
    expect(scrolled).toHaveBeenCalled()
  })
})
