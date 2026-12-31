import { timeOf } from "./queue"

// Why a catch is still on this phone and what the angler can do about it
// (S2F-202), for the logbook and bite mode. The keys are the errors sender.js
// keeps: the server's codes (ClientCatchAnswers), or http_<status> when the
// answer named no fish (0 is a redirect: expired session, terms not agreed).
const SIGN_IN = "Sign in again to send them."

// These wait and are tried again on each page load.
const ADVICE = {
  http_0: SIGN_IN,
  http_401: SIGN_IN,
  stale_token: "Reload this page to send them. You may need to sign in again.",
  other_angler: "Sign in to your own account to send them.",
  suspended: "Your account is under review. We'll try again later.",
}

// These are never sent again: the angler removes them.
const REFUSALS = {
  spot_gone: "that spot isn't yours any more.",
  species_gone: "that species isn't in the list any more.",
  too_old: "caught more than 7 days ago. Log it by hand, then remove it here.",
  invalid: "the size, bait or time wasn't accepted. Log it by hand, then remove it here.",
}

const firstSentence = (text) => `${text.split(".")[0]}.`

export const couldNotSend = ({ error }) => REFUSALS[error] && `Couldn't send: ${REFUSALS[error]}`

// The angler's catches still waiting, those that could not be sent, and what
// to do about the first ("" when only the signal is missing).
export function sortOut(queue, { offline }) {
  const items = queue?.waiting() ?? []
  const waiting = items.filter((item) => !couldNotSend(item))
  const advice = (!offline && waiting.map(({ error }) => ADVICE[error]).find(Boolean)) || ""
  return { waiting, refused: items.filter(couldNotSend), advice }
}

// Bite mode has two lines for all of it, so what does not fit is left to the
// logbook (e2e "every line of the waiting area fits").
export function biteLine({ waiting: { length: count }, refused, advice }) {
  const waits = count ? `${count} waiting` : ""
  if (!refused.length) return advice ? `${waits}. ${advice}` : waits && `Saved on this phone. ${waits} for signal.`

  const [{ error }] = refused
  const why = advice || refused.some((item) => item.error !== error) ? "see" : `${firstSentence(REFUSALS[error])} See`
  return `${waits && `${waits}. `}${advice && `${firstSentence(advice)} `}${refused.length} couldn't send: ${why} your logbook.`
}

export const catches = (count) => `${count} catch${count === 1 ? "" : "es"}`

// A catch's time in its own time zone (S2F-231), or in the phone's when it has
// none or one this browser doesn't know, which raises an error. A time without
// Z is shown exactly as typed in the form (S2F-203).
export function caughtAt(item) {
  const show = (timeZone) => new Date(timeOf(item)).toLocaleString([], { dateStyle: "medium", timeStyle: "short", timeZone })
  try {
    return show(item.caught_at.endsWith("Z") ? item.zone : "UTC")
  } catch {
    return show()
  }
}
