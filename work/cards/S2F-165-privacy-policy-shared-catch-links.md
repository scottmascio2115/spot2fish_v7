---
id: S2F-165
title: The privacy policy says what a shared catch link shows and that we note how a new angler found us
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-165-privacy-policy-shared-catch-links
depends_on: [S2F-160, S2F-161, S2F-163, S2F-168, S2F-170, S2F-171]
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
- 2026-12-23 orchestrator: merged main a290526f (trip-date test fix) into PR 418; policy text unchanged; CI running.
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
- 2026-12-22 developer: Scott's two Google Analytics changes in place word for word; `origin/main` merged in; PR 418 now at head c87bb54f, to merge after PRs 408, 413 and 425 and at least 6 hours after S2F-170 (PR 427) is live, with "Last Edited on" set to that day; CI not waited for
- 2026-12-22 orchestrator: Scott chose "Fix all three" at 18:25Z. Approved word for word: (1) "We do not allow third-party behavioral tracking or third-party advertising on Spot2fish." becomes "We do not allow third-party advertising on Spot2fish. The only third-party tracking is Google Analytics, described under "Automatically Collected Information" above."; (2) the first sentence of the cookie section becomes "We use cookies and similar technologies to operate the service, such as keeping you signed in, and, through Google Analytics, to see how people use it."; (3) the provider list gains "Google Analytics, which measures how people find and use Spot2fish;".
- 2026-12-22 developer: the three older sentences are fixed word for word, committed locally at da49d277 and not pushed (on the coordinator's word, CI runners); PR 418 on GitHub is still at c87bb54f, its body is already updated
- 2026-12-22 orchestrator: Scott chose "Use the fuller wording" at 19:38Z. The answer under "Does our site allow third-party behavioral tracking?" is now, word for word: "We do not allow third-party advertising on Spot2fish. We use Google Analytics, described under "Automatically Collected Information" above. Embedded videos, maps and link preview images load from other companies, such as YouTube, Vimeo and Google Maps, which may receive your IP address and set their own cookies." It replaces the 18:25Z text (1).
- 2026-12-22 developer: the fuller third-party answer is in place word for word; `origin/main` merged in and everything pushed; PR 418 at head 14f95686, to merge once PRs 408, 413, 425 and 430 (S2F-171) are live and at least 6 hours after S2F-170 (PR 427); CI not waited for
- 2026-12-23 developer: `origin/main` (27ad1470) merged in, "Last Edited on" set to 2026-12-23, pushed; PR 418 at head 4f67bfaf. Approved text re-checked against main plus both batch branches: no false sentence, four limits listed in ## Dev, with the final text word for word for the member email; CI gate still running
- 2026-12-23 reviewer: approve, 0 findings, at 4f67bfaf; approved wording matches word for word and holds against main + baa0a02e; CI gate is red only from the mobile trips journey, so a green gate is still needed before merge; not before 05:55:21Z on 2026-12-23

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
- 2026-12-27 orchestrator: released as v321 (03:48:33Z, `f2fc6adc`, with PR 421); CI gate and post-deploy gate (run 52052817592) success, Sentry healthy to 04:20:53Z, live page shows the new paragraphs. Date shown is 2026-12-23; S2F-175 corrects it to 2026-12-26

## Dev

PR: https://github.com/scottmascio2115/spot2fish_v7/pull/418, head `4f67bfaf7a4768aac0c707d0686d74a16d7fc456`, base `main` (`27ad1470` merged in at `8beef969`).

**Release order**: after PR 437 (S2F-168, 171, 172, 164) and the share feature (S2F-160, 161, 162, 167) are live, and at least 6 hours after S2F-170 (PR 427) went live. "Last Edited on" says 2026-12-23, in the policy and in `spec/requests/home_spec.rb`; change both if it goes out on another day. If S2F-170 is rolled back, the last sentence of the Google Analytics paragraph must come out.

**Quick checks (2026-12-23, fifth round, on the head)**
- Passed: `bin/verify --fast` (252 Ruby examples, 20 JS tests), `bin/lint`, `bin/tests-accompany-code --base origin/main`.
- `spec/requests/home_spec.rb`: 25 examples, 0 failures; the same under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end` and `leap-day`.
- `bin/e2e` not run again this round (only the date changed). Last run, on 2026-12-22 at `14f95686`: `e2e/pages.spec.ts -g "privacy-policy"`, 3 passed.
- `git merge-tree` finds no conflict with either batch branch (`aee1f63f`, `3787444d`).

**CI gate**: started by the push, still running at hand-off. The mobile trips journey is known to be red everywhere since midnight UTC and is fixed elsewhere.

### Final new and changed policy text, word for word

**New: "Information You Share Publicly or With Other Users", last paragraph**
> If you share one of your public catches, we create a link that anyone can open, including people without a Spot2fish account. The page behind the link shows the species, size, date and your display name, and the city and state only if the spot is public. It never shows the spot's name, coordinates or map. If the birth date on your account shows that you are under 18, you cannot create these links. The page and its link preview show the catch's photo only after the photo has passed an automated check. That applies to the shared page and its preview only: elsewhere in Spot2fish, photos appear without waiting for a check, as described in "How content is moderated" and "Images and Photos" below. The link stops working if you make the catch private, if it is reported and under review, or if it is deleted. Apps that already loaded a preview may keep their own copy.

**New: "Automatically Collected Information", last two paragraphs**
> When you create an account, we may record one word for how you found us, such as a shared catch link. We do not store the address of the page you came from with your account, and we do not record this word when your browser sends a Do Not Track or Global Privacy Control signal. We keep this word with your account until the account is deleted.

> We use Google Analytics to understand how people find and use Spot2fish. It sets cookies and receives the address of the page you came from. We do not load it when your browser sends a Do Not Track or Global Privacy Control signal.

**Changed: "Do we use 'cookies'?", first sentence only**
> We use cookies and similar technologies to operate the service, such as keeping you signed in, and, through Google Analytics, to see how people use it.

**Changed: "Third-party disclosure and service providers", new list entry, before Sentry**
> Google Analytics, which measures how people find and use Spot2fish;

**Changed: "Does our site allow third-party behavioral tracking?", whole answer**
> We do not allow third-party advertising on Spot2fish. We use Google Analytics, described under "Automatically Collected Information" above. Embedded videos, maps and link preview images load from other companies, such as YouTube, Vimeo and Google Maps, which may receive your IP address and set their own cookies.

**Changed: "Contacting Us", last words**
> Last Edited on 2026-12-23

### Text against the code (2026-12-23)

Read at `3787444d`, which contains main `27ad1470` and the PR 437 batch `aee1f63f`; line numbers are from there. Read, not run together. **No approved sentence was found to be false.** Limits and things the code cannot settle, for Scott to know; no wording was changed:

1. "a link that anyone can open": one exception. A signed-in angler who blocked the sharer, or was blocked by them, gets the 404 page (`app/services/catch_share.rb:60`). They can still open it signed out.
2. "If you share one of your public catches, we create a link": true for a member only while `catch_share_link` is on for them (`app/services/catch_share/rules.rb:31`). At the admins stage members have no Share button.
3. "We do not allow third-party advertising on Spot2fish": the app has no ad code, but it embeds YouTube and Vimeo players (`app/views/home/index.html.erb:165`, `app/views/posts/_link.html.erb:3`), and whether a player shows its own ads is up to that company. Not checked.
4. The Google Analytics sentences hold if production has `GA_MEASUREMENT_ID` set (`app/views/layouts/_analytics.html.erb:9-16`). Not checked: this session cannot reach spot2fish.com.

What backs the rest:
- Shared page: species, size, date, display name, place (`app/views/catch_shares/show.html.erb:10-25`); place only from a publicly listed spot (`catch_share.rb:70`); under 18 by birth date refused (`rules.rb:42`); photo and preview only with a `safe` verdict (`catch_share.rb:78`, `show.html.erb:6-7`); private, under review or deleted closes the link (`catch_share.rb:46-60`).
- Elsewhere photos show without waiting for a check (`app/jobs/moderate_photo_job.rb:15`).
- Signup word: one word from a fixed list (`app/models/user.rb:59`), dropped when the signal is sent (`app/controllers/concerns/signup_ref.rb:15-38`), no expiry, stored on the user's row. The previous page's address is not saved on the account and no longer goes to Sentry (`config/initializers/sentry.rb:46`).
- Analytics is left out on either signal (`_analytics.html.erb:9`, `app/controllers/concerns/privacy_signal.rb:19`), live with S2F-170.
- Third parties: YouTube and Vimeo players as above, Google Maps on signed-in map pages (`app/views/layouts/application.html.erb:17`), preview images from the linked site (`app/helpers/posts_helper.rb:33`).

**Red first** (`bin/rspec spec/requests/home_spec.rb`)
- Round 1, commit `6c1f4097` (20 examples, 5 failures):
  - "privacy policy explains shared catch links": expected "If you share one of your public catches...", got "Spot2fish is a social platform..."
  - "privacy policy limits the photo check to shared pages": expected to include "That applies to the shared page and its preview only"
  - "privacy policy states the age rule for shared links": expected to include "If the birth date on your account shows that you are under 18, you cannot create these links."
  - "privacy policy explains the signup source": expected "When you create an account...", got "In addition, the Application may collect..."
  - "privacy policy shows the new last edited date": expected "Last Edited on 2026-12-22", got "Last Edited on 2026-06-15"
- Round 2, commit `9138826c` (22 examples, 2 failures):
  - "privacy policy explains the signup source": expected the signup paragraph second to last in its section, got "In addition, the Application may collect..."
  - "privacy policy explains Google Analytics right after the signup source": expected "We use Google Analytics...", got "When you create an account..."
- Round 3, commit `1de0f21b` (25 examples, 3 failures):
  - "privacy policy names Google Analytics as the only third-party tracking" (replaced in round 4): got "We do not allow third-party behavioral tracking or third-party advertising on Spot2fish."
  - "privacy policy says cookies are also used through Google Analytics": got "We use cookies and similar technologies that are necessary to operate the service..."
  - "privacy policy lists Google Analytics among the service providers": got "Our cloud file-storage provider..." in the place before Sentry
- Round 4, commit `c22a54e9` (25 examples, 1 failure):
  - "privacy policy says which third parties a visit reaches": expected "...We use Google Analytics, described under...", got "...The only third-party tracking is Google Analytics..."
- Round 5, commit `feec0d31` (25 examples, 1 failure):
  - "privacy policy shows the new last edited date": expected "Last Edited on 2026-12-23", got "Last Edited on 2026-12-22"

**Files**: `app/views/home/privacy_policy.html.erb`, `spec/requests/home_spec.rb`. No new e2e test: the card names the existing page check.

**Older sentences the Google Analytics paragraph makes doubtful** (fixed on Scott's word: third-party tracking, cookies, Google missing from the provider list; the rest stay as they are)
1. The text around the provider list says providers use the data only to serve us and have no independent use of it: depends on the Google Analytics data-sharing settings, not checked.
2. COPPA, "We do not let third-parties, including ad networks or plug-ins, collect PII from children under 13": analytics loads on public pages before anyone's age is known, and COPPA counts cookie identifiers as personal information.
3. "You can stop all collection of information by the Application by deleting your account or, on mobile, uninstalling": analytics also runs for visitors without an account.
4. "Automatically Collected information for up to 24 months": depends on the retention setting in Google Analytics, not checked.
5. "We honor Do Not Track signals and do not track, plant cookies...": S2F-170 covers analytics, but the app still sets its own session cookie, and `_ga` cookies from earlier visits stay. The section also does not mention Global Privacy Control.
6. "Users can visit our site anonymously": without a signal, visitors get an analytics cookie identifier.
7. "Blog view counts": "no cookie is set" and "visits cannot be linked to you or followed from one day to the next" are true of our own counter, but blog pages load Google Analytics too.
8. "all of which activities will take place in the United States": Google may process data elsewhere; not checked.
9. "When do we collect information?" lists only things a person does (registering, posting), not simply visiting a page.

## Review
Verdict: approve

Round 1. Head `4f67bfaf7a4768aac0c707d0686d74a16d7fc456`, base `27ad1470`, read in full. Release state read at `baa0a02e` (contains main).

Findings: none.

**Conditions for the releaser (not findings)**
- `CI gate` on this head is red. The only failed job is Playwright e2e, with one failed test: `[journeys-mobile] trips: create with spots...`, an error in the date picker's month switch (226 passed, 1 skipped). This diff touches neither. Red is not a pass: merge needs a green gate on the final head, after the date fix lands and is merged in.
- Not before 05:55:21Z on 2026-12-23 (`work/decisions.md`: S2F-170 live as v277 since 23:55:21Z), and after both batches are live.
- "Last Edited on" is right only if it goes live on 2026-12-23. Otherwise change the policy and the spec first.

**What was checked**
- Wording: rebuilt from the card's own design text and Log quotes by script, then compared with the page. The three new paragraphs, the provider entry and the third-party answer are equal; the cookie section starts with the approved sentence. The approvals are taken as the card records them.
- Nothing else changed: the page diff has only those five places and the date. HTML is balanced and the paragraphs sit where the card says.
- Truth at release: every new sentence holds in the code (`catch_share.rb`, `catch_share/rules.rb`, `catch_shares/show.html.erb`, `signup_ref.rb`, `registrations_controller.rb`, `_analytics.html.erb`, `sentry.rb`).
- Specs: each new or changed sentence was deleted from the page in turn (20 runs); `home_spec.rb` failed every time. Merged with `baa0a02e` (no conflict), the home, catch share, signup source and privacy signal request specs pass: 280 examples, 0 failures.
- Red first: each failing spec commit comes before its text commit in the branch history.

**The four limits in ## Dev**: none stops this.
1. Blocked anglers get a 404: Scott should know. The link also closes when the sharer has three or more items under review or the flag is turned off; the policy does not say its list is complete.
2. Flag stage: no action. The sentence starts with "If you share", and the policy must be live before the flag widens.
3. Ads inside YouTube or Vimeo players: Scott should know. The app has no ad code of its own.
4. `GA_MEASUREMENT_ID`: settled. `work/decisions.md` (2026-12-22) records Google Analytics loading in production.

**The nine older sentences in ## Dev**: none stops this. Analytics already runs in production, so they are as doubtful on today's page, which also still says there is no third-party behavioral tracking. Holding this back leaves the less accurate page up.
- Scott should decide soon, ideally with legal advice: 2 (COPPA; the flat "we do not let third-parties... collect" is the most serious), 5 (Do Not Track: "do not... plant cookies", while the session cookie, and embedded videos and maps, still load), 3 (deleting the account "stops all collection").
- Scott can settle in the Google Analytics settings: 1 (data sharing with Google; this change adds Google to the list that sentence covers, so check it first) and 4 (retention of 24 months or less).
- Scott should just know: 6, 7, 8, 9.
- One more, not in the list: the new text mentions "the birth date on your account", but the list of information collected at registration does not name the birth date. Older gap.

Optional: none.

Review-only principles: 1 ok, 2 n/a, 3 n/a (no disabled checks), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 n/a (text in an existing page), 12 ok
