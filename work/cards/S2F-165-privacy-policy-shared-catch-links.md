---
id: S2F-165
title: The privacy policy says what a shared catch link shows and that we note how a new angler found us
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-165-privacy-policy-shared-catch-links
depends_on: [S2F-160, S2F-161, S2F-163, S2F-168, S2F-170]
touches_schema: false
ios: false
flag: none
hard_stop: [product]           # legal text: Scott approves the wording
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
pr: 418
---

## Why
The policy says what "other users" can see, but a shared catch is open to people without an
account, and S2F-163 records how a new angler arrived. The policy should say both before members
get the Share button. It is its own card so that its wording holds up nothing else.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. The "Information You Share Publicly or With Other Users" section of `/privacy-policy` carries final text 1 word for word, with the age sentence that matches Scott's answer to S2F-160 question 1 and neither of the others. It says the wait for an automated photo check applies to the shared page and its preview only, so it does not contradict "How content is moderated" or "Images and Photos", which stay unchanged.
   Verify: e2e: `e2e/pages.spec.ts` (existing `/privacy-policy` page check) · integration: `spec/requests/home_spec.rb` "privacy policy explains shared catch links", "privacy policy limits the photo check to shared pages", "privacy policy states the age rule for shared links"
2. The "Automatically Collected Information" section carries final text 2 word for word: one word for how a new angler found us, not the address of the page they came from, and nothing recorded when the browser sends Do Not Track or Global Privacy Control.
   Verify: integration: `spec/requests/home_spec.rb` "privacy policy explains the signup source"
3. The policy ends with "Last Edited on" and the date this change was made, not 2026-06-15.
   Verify: integration: `spec/requests/home_spec.rb` "privacy policy shows the new last edited date"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Final text 1, a new paragraph right after the one ending "because sharing a spot reveals its exact location to the recipient." and before "How do we use your information?":
  > If you share one of your public catches, we create a link that anyone can open, including people without a Spot2fish account. The page behind the link shows the species, size, date and your display name, and the city and state only if the spot is public. It never shows the spot's name, coordinates or map. [AGE SENTENCE] The page and its link preview show the catch's photo only after the photo has passed an automated check. That applies to the shared page and its preview only: elsewhere in Spot2fish, photos appear without waiting for a check, as described in "How content is moderated" and "Images and Photos" below. The link stops working if you make the catch private, if it is reported and under review, or if it is deleted. Apps that already loaded a preview may keep their own copy.
- [AGE SENTENCE] is exactly one of these, by Scott's answer to S2F-160 question 1:
  - 1a no, 1b accounts with no birthdate may share (the defaults): "If the birth date on your account shows that you are under 18, you cannot create these links."
  - 1a yes: "Anglers aged 13 to 17 can create these links too."
  - 1a no, 1b no: "You can create these links only if the birth date on your account shows that you are 18 or older."
- Final text 2, a new paragraph at the end of "Automatically Collected Information", before "Blog view counts":
  > When you create an account, we may record one word for how you found us, such as a shared catch link. We do not store the address of the page you came from, and we do not record this word when your browser sends a Do Not Track or Global Privacy Control signal.
- Final text 3: in the last line, "Last Edited on 2026-06-15" becomes "Last Edited on" plus the date the developer makes the change (YYYY-MM-DD, a fixed date in the file, never computed).
- Only these three changes. Every other sentence of the policy stays as it is.
- Must be live before Scott widens `catch_share_link` past admins.

## Out of scope
- Any other policy or terms change, App Store privacy answers, emailing members about it.

## Open questions
1. For Scott: are final texts 1 to 3 approved as written, with the age sentence that follows from your answer to S2F-160 question 1?
2. For Scott: the policy promises to tell members about changes "by posting the new Privacy Policy on this page, and informing you via email". Should this change be emailed? The card sends nothing either way: a mailing would be its own card or something Scott sends himself. No default; the refiner cannot settle a legal promise.

3. For Scott (added by the judge): final text 2 sits under "Automatically Collected Information", which the retention section says we keep for up to 24 months and then only in aggregate. S2F-163 keeps the word on the account with no end date. Judge's proposal: end final text 2 with "We keep this word with your account until the account is deleted." If Scott approves it, it becomes part of final text 2. The alternative is erasing the word after 24 months, which needs its own card.

## Notes for the developer
- Files: `app/views/home/privacy_policy.html.erb`, `spec/requests/home_spec.rb`.
- Check the text against what S2F-160, S2F-161 and S2F-163 actually shipped; if they differ, correct the text and ask again.
- The specs compare text with whitespace collapsed, since the ERB wraps lines.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: revise (gate 1 round 1); needs Scott as well (product: legal text and the email promise). Fixes:
  1. `depends_on` is empty, but the Notes say to check the text against what S2F-160, S2F-161 and S2F-163 shipped. Set it to those three.
  2. The policy says twice that photos are not proactively screened or reviewed before they appear; proposed text 1 says the photo shows once it has passed our automated check. Propose wording that fits both, for example that this applies to the shared page only, and show Scott the final text.
  3. "Only these two additions" leaves "Last Edited on 2026-06-15" in place. Update that date in this card.
  4. Text 2 and criterion 2 should say nothing is recorded when the browser sends Do Not Track or Global Privacy Control, matching S2F-163 fix 1.
- 2026-12-21 refiner: gate 1 fixes 1 to 4 applied; the final text is in Design decisions, with one age sentence per possible answer to S2F-160 question 1
- 2026-12-21 judge: approve (gate 1 round 2): fixes 1 to 4 all applied; 3 criteria with Verify paths. Conditional: no development until Scott approves the final wording, including new question 3 (how long the signup word is kept, missed in round 1), and answers S2F-160 question 1 and the email question
- 2026-12-22 orchestrator: Scott chose "Approve, and draft the email" on the decision card at 14:32Z. Approved word for word: final text 1 with age sentence 1a-no/1b-yes ("If the birth date on your account shows that you are under 18, you cannot create these links."), final text 2 ending with "We keep this word with your account until the account is deleted.", and the new date. The member email is a separate draft he sees before anything is sent.
- 2026-12-22 developer: approved text in place word for word; PR 418 opened against main, head 89d0df76, to merge after PRs 408 and 413; two signup sentences do not fully match the code (see ## Dev); CI not waited for
- 2026-12-22 orchestrator: Scott chose "Keep it, respect the signal" on the Google Analytics card at 16:47Z. Two changes to the approved text, as quoted on that card: in final text 2 "We do not store the address of the page you came from" becomes "We do not store the address of the page you came from with your account"; and a new paragraph: "We use Google Analytics to understand how people find and use Spot2fish. It sets cookies and receives the address of the page you came from. We do not load it when your browser sends a Do Not Track or Global Privacy Control signal." The code that makes the last sentence true is S2F-170, which must be live first or ship together.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev

PR: https://github.com/scottmascio2115/spot2fish_v7/pull/418, head `89d0df76843c23488a9e87a721f52126ed92245a`, base `main` at `95300df5`. Merge after PRs 408 and 413.

**Quick checks (2026-12-22, on the head)**
- Passed: `bin/verify --fast` (218 Ruby examples, 20 JS tests), `bin/lint`, `bin/tests-accompany-code --base origin/main`.
- `spec/requests/home_spec.rb`: 20 examples, 0 failures; the same under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end` and `leap-day`.
- `bin/e2e e2e/pages.spec.ts -g "privacy-policy"`: 3 passed (two sign-in setup tests and the existing page check). Run from a copy of the script with its own ports and Redis database.

**CI gate**: started by the push, not waited for.

**Red first** (`bin/rspec spec/requests/home_spec.rb`, commit `6c1f4097`, 20 examples, 5 failures)
- "privacy policy explains shared catch links": expected "If you share one of your public catches...", got "Spot2fish is a social platform..."
- "privacy policy limits the photo check to shared pages": expected to include "That applies to the shared page and its preview only"
- "privacy policy states the age rule for shared links": expected to include "If the birth date on your account shows that you are under 18, you cannot create these links."
- "privacy policy explains the signup source": expected "When you create an account...", got "In addition, the Application may collect..."
- "privacy policy shows the new last edited date": expected "Last Edited on 2026-12-22", got "Last Edited on 2026-06-15"

**Files**: `app/views/home/privacy_policy.html.erb`, `spec/requests/home_spec.rb`. No new e2e test: the card names the existing page check.

**Text against the code** (S2F-160 at `64a2f73d`, S2F-161 at `184bafe3`, S2F-163 on `main`). Final text 1 matches. Two parts of final text 2 do not fully match; the approved text was not changed:
1. "we do not record this word when your browser sends a Do Not Track or Global Privacy Control signal": `SignupRef#remember_signup_ref` checks the signal only on the request that brings the word. `RegistrationsController#build_resource` does not check it again. In a throwaway spec, a visit to `/?ref=catch_share` without the signal, then a sign-up with `DNT: 1` and `Sec-GPC: 1`, stored `catch_share`. A small code fix would make the sentence true: skip `signup_source` when the sign-up request carries either signal.
2. "We do not store the address of the page you came from": true of the account and our database. But the comments in `config/initializers/sentry.rb` say error events carry the `Referer` header, and its hook removes only the query string. Google Analytics or Plausible, if configured in production, may also receive the referring page. Not checked: whether either is configured.

**For the reviewer**
- The Share button that creates the links is S2F-162 (PR 415). Until it ships, "we create a link" describes something nobody can do yet. The age rule is enforced when the link is opened (404 for an angler under 18).
