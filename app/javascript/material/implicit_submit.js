// Enter in a single-line field submits its form: every native <input> does it
// ("implicit submission"), and keyboard and screen-reader users rely on it.
// <md-outlined-text-field> is a custom element, so the browser does not; without
// this, Enter in the sign-in or Skipper field did nothing.
//
// The form's own submit control is clicked, so everything a pointer submit
// does still applies (validation, the submitter Turbo disables while the
// request is in flight). A handler that already claimed the key (the species
// combobox choosing an option, the place search picking a suggestion) has
// called preventDefault and is left alone. A held key repeats: only the first
// keydown counts, so one press can never send a form twice.
const SUBMITTERS = 'md-filled-button[type="submit"], md-outlined-button[type="submit"], md-text-button[type="submit"], '
  + 'button[type="submit"], button:not([type]), input[type="submit"]'

export function submitOnEnter(event) {
  if (event.key !== "Enter" || event.defaultPrevented || event.repeat || event.isComposing) return
  if (event.shiftKey || event.ctrlKey || event.altKey || event.metaKey) return

  const field = event.target?.closest?.("md-outlined-text-field")
  if (!field || field.type === "textarea" || field.getAttribute("type") === "textarea") return

  const form = field.form || field.closest("form")
  if (!form) return

  event.preventDefault()
  const submitter = [...form.querySelectorAll(SUBMITTERS)].find((control) => !control.disabled)
  if (submitter) submitter.click()
  else form.requestSubmit()
}
