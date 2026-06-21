# Feature: Trophy Case — Spot2Fish (Ralph Loop Spec)

Build a Trophy Case feature on top of the existing catches workflow. This file is
the task spec for an autonomous Ralph loop. It converges on one signal:
**`bin/verify` exits 0 with no new failures.**

> Legend: `- [ ]` = to do · `- [x]` = done and verified
> Rule: never check a box until its **Verify** line passes AND `bin/verify` is green.

---

## Loop contract (read first)

- Work only on AUTONOMOUS items below, top to bottom.
- For each item: implement, then run `bin/verify`. Fix anything you break.
- Check a box only when its **Verify** line is satisfied AND `bin/verify` exits 0
  with no new failures vs. baseline.
- Never attempt DEFERRED items. List them in the final report; do not mark done.
- Follow the DESIGN DECISIONS exactly. Do not invent alternative rules.
- When every AUTONOMOUS box is checked and `bin/verify` is green, write a CHANGES
  summary + restate DEFERRED, then output the completion promise.

## The one signal

```bash
bin/verify   # bin/rspec && bin/rubocop && bin/brakeman && yarn test
```

If `bin/verify` does not exist, create it as the first task.

---

## DESIGN DECISIONS (authoritative — do not deviate)

1. **Two trophies per species:** one for greatest **length**, one for greatest
   **weight**. They are independent and may be held by different catches.
2. **Eligibility:** every catch competes. A catch is eligible for the LENGTH
   trophy only if it has BOTH a photo AND a non-null length. Eligible for the
   WEIGHT trophy only if it has BOTH a photo AND a non-null weight. No photo →
   no trophy, regardless of size.
3. **Privacy:** all catches are public, but the associated **spot** may be
   private. A catch tied to a private spot CAN win a trophy. The trophy case and
   feed must NOT reveal a private spot's location, name, or coordinates — render
   a redacted placeholder (e.g. "Private spot") instead. Public-spot trophies
   display the spot normally.
4. **Tiebreaker:** if two catches tie on the measured value, the one with the
   earliest `created_at` holds the trophy. Awarding must be deterministic and
   idempotent (re-running award logic yields the same holder).
5. **Auto-award:** when a catch is created or updated, automatically re-evaluate
   the length and weight trophies for that catch's species. If it surpasses the
   current holder (or ties earlier), it takes the trophy; the prior holder loses it.
6. **Species are data-driven:** seed a default species list (see item 1). Do not
   hardcode species names in logic.

---

## AUTONOMOUS — the loop owns these

### 0. Establish the verification gate
- [ ] Create executable `bin/verify` running, fail-fast: `bin/rspec`,
  `bin/rubocop`, `bin/brakeman`, `yarn test`. Single exit code.
  - **Verify:** `bin/verify` runs end-to-end and returns one exit code.

### 1. Species catalog
- [ ] Add a `Species` model (or extend the existing fish/species table if one
  exists — check first) with a unique name and an optional habitat field.
  Provide a seed of common freshwater + saltwater species
  (e.g. Largemouth Bass, Smallmouth Bass, Bluegill, Crappie, Walleye, Northern
  Pike, Muskellunge, Channel Catfish, Flathead Catfish, Rainbow Trout, Brown
  Trout, Brook Trout, Lake Trout, Yellow Perch, Striped Bass, Carp, Redfish,
  Snook, Tarpon, Flounder, Bluefish, Mahi-Mahi, King Mackerel, Cobia).
  - **Verify:** migration runs; `db/seeds.rb` (or a seed file) populates species;
    a model spec asserts uniqueness and seed count.

### 2. Catch measurements
- [ ] Ensure `catches` has `length`, `weight`, and a unit convention (document
  units in a comment or a constant). If a column is missing, add it via migration.
  Associate each catch with a `species` (FK).
  - **Verify:** schema reflects length, weight, and species_id; migration clean;
    model spec covers the association.

### 3. Trophy model & award logic
- [ ] Add a `Trophy` model keyed by `(species_id, category)` where category is
  `length` or `weight`, holding a reference to the winning `catch`. Unique index
  on `(species_id, category)`.
- [ ] Implement an idempotent award service/concern that, given a catch,
  re-evaluates both categories for its species per DESIGN DECISIONS 2–5 and
  updates trophy holders. Wire it to run after catch create/update (callback or
  job — if a job, use the app's existing adapter).
  - **Verify:** unit specs cover: photo-less catch never wins; longest/heaviest
    wins; tie resolves to earlier `created_at`; prior holder is displaced;
    re-running the service is idempotent.

### 4. Trophy case display
- [ ] Add a Trophy Case view listing, per species, the length-trophy and
  weight-trophy holders with the required photo, the value, and the angler.
  Render the spot ONLY when the associated spot is public; otherwise show the
  redacted placeholder (DESIGN DECISION 3).
- [ ] The trophy case should have unique and engaging styling, that follows the ux and ui of the app but is special, the ux/ui should recoginize that its a trophy fish
  - **Verify:** request/system spec asserts trophies render with photo + value;
    a spec asserts a private-spot trophy hides spot location but still displays.

### 5. Comments on trophies
- [ ] Make trophies commentable, reusing the existing comments mechanism
  (`app/models/comment.rb` and related). Surface the comment thread on the
  trophy case display.
  - **Verify:** spec creates a comment on a trophy and asserts it renders.

### 6. Reporting trophies
- [ ] Make trophies reportable for offensive content, reusing the existing
  `Reportable` concern (`app/models/concerns/reportable.rb`) and report workflow.
  - **Verify:** spec reports a trophy; asserts it enters the existing
    `not_under_review`/review workflow like other reportables.

### 7. Feed integration
- [ ] When a trophy is awarded (or changes holder), surface it in the feed,
  consistent with how catches/posts appear (`feed_controller.rb`). Respect the
  same private-spot redaction in the feed card.
  - **Verify:** feed spec asserts a newly awarded trophy appears; a private-spot
    trophy in the feed hides the spot location.

### 8. Eager-loading & N+1 safety
- [ ] Ensure trophy-case and feed queries eager-load species, catch, photo,
  angler, and comments to avoid N+1. (If `bullet` is configured to raise in test,
  this is enforced automatically.)
  - **Verify:** full `bin/rspec` passes with no N+1 raised on trophy/feed paths.

---

## DEFERRED — loop must NOT attempt (human/product/ops)

- [ ] Finalize the canonical species list with product (the seed is a placeholder).
- [ ] Confirm unit policy (imperial vs metric, display formatting) with product.
- [ ] Decide whether historical/legacy catches get backfilled into trophies, and
  if so run a one-off backfill in staging/prod.
- [ ] Visual/UX design of the trophy case (Material 3 polish, badge art).
- [ ] Moderation policy for reported trophies (who reviews, SLA).
- [ ] Staging smoke test: award flow end-to-end, private-spot redaction verified
  against real data, feed placement reviewed.

---

## Already in place (reuse, do not rebuild)

Catches workflow, comments mechanism, `Reportable` concern + report workflow,
feed controller with eager-loads, photo attachment on catches, spot privacy
(`visibility`) and `public_spots` scope.
