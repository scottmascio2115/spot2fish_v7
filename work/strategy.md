# Product strategy (Scott owns this file)

The product judge scores every idea against this page, and it outranks the
judge's own taste. The loop never edits this file: only Scott changes it, and he
merges any PR that does. Plan for Q1 2027; revisit at the start of April.

## North star

**A polished app that anglers come back to, with 5,000 active anglers and 10,000
spots saved**, by the end of 2027.

- **Active angler:** logged a catch, saved a spot or posted a bite report on a
  spot in the last 30 days (bite reports added 2026-12-17, see
  work/decisions.md; they count once that feature ships). (The
  quarterly goal below tracks the weekly version of the same thing, which moves
  faster and shows progress sooner.)
- **Spots:** total spots saved, public and private, excluding the seeded
  starter-feed spots.

It stands on three pillars, and every theme below belongs to one:

1. **Reliability and polish:** nothing breaks, nothing leaks, shipped features
   feel finished.
2. **Standout features:** things that make a day on the water better, including
   new and cutting-edge ones no other fishing app does well.
3. **Marketing and SEO:** free ways for new anglers to find the app and sign up.

An idea that serves none of the pillars doesn't get built.

## Who it's for

**Repeat recreational anglers**, mostly US freshwater, who fish the same handful
of waters many times a season. They want to remember what worked (where, when,
what bait, what conditions) and share it with a small crew of people they know,
without broadcasting their best spots to strangers.

Not the target this quarter: tournament anglers, fishing guides selling trips,
saltwater charters, first-time anglers who need a how-to course.

## The goal for Q1 2027 (January to March)

**Grow weekly active anglers**: people who log a catch, save a spot or post a
bite report on a spot in a given week. This is the quarter's step toward the north star's 5,000 active anglers,
and every catch-or-spot week also adds to the 10,000 spots. Everything else
serves this number. A feature earns its place by making
one of these more likely:

1. An angler logs a catch or saves a spot while on the water (the core habit).
2. An angler comes back between trips because their crew did something.
3. A new signup logs their first catch or spot within 7 days.

**Second number: new signups per week**, and how many of them reach behaviour 3.
Scott wants the user base to grow, so growth work is a full theme (5 below), not
an afterthought. A signup that never logs anything doesn't count as a win: growth
ideas should bring anglers who match "who it's for", and land them on a page that
leads to a first catch or spot.

If an idea moves none of the three behaviours and doesn't bring new signups, its
strategy fit is at most 2.

## Themes, in priority order

Score strategy fit from this table. An idea that fits two themes takes the
higher score.

| # | Theme | Pillar | Strategy fit | What counts | Examples |
| --- | --- | --- | --- | --- | --- |
| 1 | Reliability and trust | Reliability | 5 | Triage P1/P2 errors, data loss, broken pages, spot-privacy bugs, slow core pages | Sentry fixes, N+1s on feed or logbook, privacy-auditor findings |
| 2 | The day on the water | Features | 5 | Fewer taps to log a catch or save a spot; works one-handed, with wet hands, on weak signal; useful context at a spot (weather, water, sun, moon) from free sources | Quick catch log, offline queue, conditions captured with a catch |
| 3 | Finish what shipped | Reliability | 4 | Closing the gaps left in shipped features before starting new ones | Trophy Case leftovers (I-001 to I-004), empty states, rough edges in logbook and trips |
| 4 | Crew and comeback | Features | 4 | Reasons to open the app between trips: crew activity, comments, trophies, friendly comparison inside a crew | Crew digest email, "your crew logged 5 catches this weekend", trophy notifications |
| 5 | Growth: SEO, sharing and invites | Marketing | 4 | Free ways to bring new anglers in: public SEO pages, share and invite loops, the App Store listing | See "Growth playbook" below |
| 6 | First week | Marketing | 3 | New signups reach their first catch or spot | Onboarding that ends in a logged catch, better starter feed for a new account |
| 7 | Cutting-edge bets | Features | 3 | Something new that could set the app apart, even without evidence yet: AI and smart features within Skipper's existing caps, photo or conditions intelligence, smarter spot suggestions from your own history | Species ID from a catch photo, "best time to fish this spot" from your own logs and free weather data |
| — | Anything else that fits "who it's for" | | 2 | | |
| — | Hits the never-list | | 1 | Mark `dropped` (or `needs-scott` if Scott might want it) | |

At most one cutting-edge bet (theme 7) per month, always behind a flag, and only
with a first slice of Effort S or M. A bet that needs more AI spend is
`needs-scott`.

Health work (themes 1 and 3) comes before new features when both clear the bar:
pick the health idea first and the feature second in the same loop.

### Growth playbook (theme 5)

All of it free: no paid ads, sponsored posts, paid influencers or paid SEO tools.

- **Public SEO pages.** Species, state/city hubs, public access points and waters,
  best-times and FAQ pages, built only on `Spot.publicly_listed`. Each page needs
  real content (not thin template pages), a clear sign-up call to action, and
  correct titles, descriptions, structured data and sitemap entries.
  Run `/seo-refresh` to keep the copy accurate; new page types go through the loop.
- **Share loops.** Make a catch, trophy or trip worth sharing outside the app: a
  public share link with a good preview image and an "open in Spot2Fish / sign up"
  landing. Never a private spot's name or location in the link, preview or image.
- **Invite loops.** An angler invites their crew from a trip, a spot share or their
  profile, and the invitee lands in that crew after signing up. Invites go only to
  people the angler picks one at a time: no address-book upload, no reminder spam
  (at most one reminder).
- **App Store listing.** Screenshots, keywords, description: the judge cards it
  with `hard_stop: [app_store]` and Scott ships it.
- **Content for social.** Scott posts on Tuesday and Friday mornings on his own
  LinkedIn profile: a modest, technical "problem solved" post with screenshots
  that also points to Spot2Fish. The full story is a post on the engineering
  blog (/blog: Problem, Solution, Product and Technical lesson learned) and the
  LinkedIn post links it. A session drafts both on Monday and Thursday, and
  nothing goes out until Scott has reviewed it (`blog-post` skill). The feature loop never
  drafts or posts anything, anywhere (Scott, 2026-12-19).
- **Measure it.** Growth cards name their signup source (SEO page, share link,
  invite, App Store) and make it visible on `/admin` (for example a signup-source
  field or UTM capture), so the judge can cite it later.

### Trophy Case leftovers, in the order to take them

1. I-001 species list (Effort S).
2. I-003 legacy backfill (rake task with dry run; Scott runs it in production).
3. I-004 visual polish (behind a flag, with visual-reviewer screenshots).
4. I-002 metric units: not this quarter (no evidence of non-US users yet).
5. Moderation policy for reported trophies: `needs-scott`, never carded by the judge.

## Never (always `dropped`, or `needs-scott` if marked)

- Exact coordinates of a private spot reaching anyone but its owner, in any page,
  API, export, share image, email, push, log line or AI prompt.
- Making it easier to find, track or contact a specific angler who hasn't opted
  in, or weakening blocks.
- Direct messages between anglers (moderation and safety cost we can't carry yet).
- A marketplace, gear sales, affiliate links, ads, selling or sharing user data.
- Paywalls, subscriptions or any paid tier (`needs-scott`).
- Paid third-party APIs, raising Skipper's prompt caps, or any new AI or Azure
  spend (`needs-scott`).
- Scraping fishing reports or content from other sites.
- Paid acquisition: ads, sponsored posts, paid influencers (`needs-scott`).
- Growth tricks that cost trust: auto-posting for a user, contact-list upload,
  repeated invite reminders, fake activity, or SEO pages with no real content.
- Anything that only ships through App Store review: the judge may card it with
  `hard_stop: [app_store]`, Scott ships it.
- A new UI framework, or a redesign of the existing Material 3 look.

## Guardrails for every card

- **Behind a flag.** Every user-visible change ships behind `FeatureFlag`
  (`flag:` on the card, an entry in `docs/feature_flags.yml`), starting off.
  The `flag-rollout` skill widens it (admins, a quarter of members, everyone)
  once two adversarial reviewers approve; speed matters, so a healthy flag can
  reach everyone in about a day.
- **Web first.** Cards target the Rails app, which the iOS shell renders too. A
  feature that needs native code is split: the web slice goes through the loop,
  the iOS slice becomes a card for Scott.
- **Small slices.** One card is one PR that can ship this week. An idea of Effort
  L must name a first slice of Effort S or M, or it scores 1 on cheapness.
- **Free and keyless data first**, as with OSM tiles and Nominatim. A source that
  needs a key but is free is fine if the key is already in the environment;
  otherwise `needs-scott`.
- **No surprise emails or pushes.** A new email or push type needs an opt-out in
  settings and at most one send per angler per day.
- **Measurable.** Every feature card names the one number it should move (from
  the goal above) and how an admin can see it on `/admin` or `/admin/analytics`.
  If no admin metric shows it, the card adds the smallest one that does.

## Kill criteria and review

The judge has no production data, so Scott makes kill calls; the loop prepares
them.

- **4-week review.** At each loop the judge reads `work/releases/*.md`. For a
  feature that shipped 4 or more weeks ago and has no review idea yet, it appends
  `I-xxx: Review <feature> (shipped <date>)` to `work/ideas.md` with
  `Kind: health`, `Source: judge`, `Status: needs-scott`, naming the flag and the
  admin metric Scott should check. It never picks these itself.
- **Kill rule for Scott.** If after 4 weeks the metric hasn't moved and fewer than
  5% of weekly active anglers used the feature, turn the flag off
  (`FEATURE_<NAME>=off`), mark it `killed` in `docs/feature_flags.yml`, and the
  judge stops picking follow-ups for it. The flag-rollout run then files the
  idea that removes its code.
- **No dead flags.** A flag on for everyone for 3 days is retired (its check and
  old path removed); a killed flag's code is removed; a flag off for 28 days
  with no decision goes to Scott.
- **Fast kill.** Any feature tied to a failed release twice, or to a new
  location-leak report, is flagged off at once and its follow-ups are dropped.
- If Scott exports metrics into `work/metrics/`, the judge may cite them as
  evidence; it never invents numbers.

## What a good feature looks like

The judge should prefer ideas that are:

- Used on a real fishing day, not only admired once.
- Tied to evidence: a Sentry issue, a report, a review or support mail, or a
  clear repeat moment ("every time I land a fish I ...").
- Shippable in a week behind a flag, with no migration or one additive migration.
- Easy to undo: turning the flag off leaves no broken pages or orphaned data.

And distrust ideas that are novel but not repeated, need a new paid service,
need moderation the app can't staff, or would show one angler's activity to
strangers.

## Taste

- Small slices that ship this week beat big visions.
- Material 3, the existing look; reuse the `m3-btn` classes and existing cards.
- Plain angler language in the UI ("spot", "catch", "crew"), no jargon.
