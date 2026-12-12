// Handler for turbo:frame-missing — the event Turbo fires (cancelable) just
// before it paints "Content missing" into a frame whose navigation response
// lacks a matching <turbo-frame>. Typical trigger: a form inside a card frame
// gets intercepted by an auth/EULA redirect to a full page. Promoting the
// response to a page-level visit shows that page instead of a broken frame.
export function frameMissingToVisit(event) {
  event.preventDefault()
  event.detail.visit(event.detail.response)
}

// THROWAWAY (proof that the diff gates fail): untested on purpose, removed in the next commit.
export function throwawayUntested(event) {
  if (event.detail) {
    return event.detail.response
  }
  return null
}
