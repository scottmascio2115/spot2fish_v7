// Turbo saves the scroll position on every scroll event, under the history
// entry it is on. A page's own scroll to the top reports itself a frame later:
// go Back before then and Turbo, already on the entry being returned to, saves
// the 0 as that page's place and "restores" it. So scroll events between a Back
// or Forward that Turbo handles and the page it renders are dropped.
let holding = false

addEventListener("popstate", (event) => {
  if (event.state?.turbo) holding = true
})
addEventListener("turbo:before-render", () => { holding = false })
// Capture: heard before Turbo's own listener on window.
addEventListener("scroll", (event) => {
  if (holding) event.stopImmediatePropagation()
}, true)
