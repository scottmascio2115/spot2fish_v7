---
name: feature-video
description: Draft a narrated, captioned video and a LinkedIn post for the Spot2Fish page about one feature that is on for every angler. Use from the flag rollout's announce step, or when Scott asks for a feature video. Makes files for him to review; never posts.
---

# Feature video for the Spot2Fish LinkedIn page

Scott asked for this on 2027-01-02. When a feature anglers can see reaches everyone, he gets a video and a post, reviews them, and posts them himself from the Spot2Fish page. **Nothing here posts**, and nobody else may: no LinkedIn call, no browser, no `bin/linkedin-post` (that is his personal profile).

`$ARGUMENTS` is a flag name from `docs/feature_flags.yml`. Drafts live in `/mnt/project-files/feature-videos/<flag>/`, the folder `bin/flag announce` checks.

1. **Is it a video?** Read the flag's entry, its views and its card. Every new thing an angler can see or do gets one. Only a change nobody would notice (a fix, a safety prompt, a corrected time) doesn't: write one line with the reason to `skipped.md` in that folder, say so in the run summary so Scott can ask for it anyway, and stop.
2. **Set up.** Boot the app (`.claude/skills/run-app`) with `FEATURE_<NAME>=on` for this flag and every other one `bin/flag status` shows as `on`, or the screens show forms anglers no longer see, on a development database, and run `bin/rails runner script/feature_video/angler.rb`. Start `bin/feature-video setup` at the same time. Work in `/tmp/feature-videos/<flag>/`.
3. **Made-up data** (Scott, 2027-01-02: it must look realistic and not be offensive in any way). Use the angler, spots and baits `script/feature_video/angler.rb` makes. Anything you add follows the rules at the top of that file: plain and believable, sizes and seasons a real angler would log, no jokes, double meanings, slurs, politics, alcohol or drugs, and no real person, business, tribe or known fishing spot. Seeded users and their posts don't belong in the picture, and neither do photos of people.
4. **Film it.** Write a short script with `script/feature_video/capture.mjs` (its header shows how). Walk the feature the way an angler would, and take a shot after every step. Maps stay out of the picture: their tiles don't load here.
5. **Write `video.json`** (format below). Hook first: the moment on the water this is for. Then about six short lines, one idea each, in an angler's words. Say only what the screens show and the code does, for anglers it is on for today; read the code before promising "private", "offline" or "automatic". Write "Spot to Fish" in `say`, "Spot2Fish" in captions.
6. **Build it.** `bin/feature-video voice <dir>` prints how long each line lasts: set the times from that. Then `check`, `still <dir> <seconds>` for one moment per shot, tap and the end card, and `build`.
7. **Look at it as a stranger.** Open every still: no cut-off or overlapping text, the tap dot on the button, the caption matching the screen. Read every line `check` prints, and every caption, out loud in your head: could it offend anyone, in any reading, or does it look made up? If in doubt, change the data and film again. Then confirm with `ffprobe` that the file has sound and the length you meant. You can't hear it: say so, don't claim the voice sounds right.
8. **Write the post**, as Spot2Fish to anglers: the moment, what the feature does, what to try, https://www.spot2fish.com, one question, then `#Fishing`, one tag for the subject and `#Spot2Fish`. Under 120 words, plain, no dates, no claims about other apps, nothing about how the video was made. Its facts get the same check as the narration.
9. **Hand it over.** Copy `video.mp4` to `/mnt/project-files/feature-videos/<flag>/<flag>.mp4`, then `video.json`, your capture script and last `post.md` (the post, then the narration with its times). `post.md` marks the feature as done, so it goes in last. Send Scott one message with the video attached, the post ready to paste, and that the screens use a made-up angler. His changes are made in that thread.

Stop after two failed tries at the same step, and tell Scott what is in the way. A video never holds up a flag or a release.

## video.json

Times are seconds; the whole video is at most 30, and the end card gets the last 3 to 4.

```json
{
  "name": "Bite mode", "tagline": "One tap per fish", "end": 23.4, "length": 27.2,
  "lines": [{ "at": 0.2, "say": "The fish are biting. Nobody wants to stop and fill in a form." }],
  "captions": [{ "at": 0, "text": "The fish are biting. Nobody wants to stop and fill in a form." }],
  "shots": [{ "at": 0, "image": "form", "top": 480 }, { "at": 7.9, "image": "start", "scroll": 98, "top": 336 }],
  "taps": [{ "at": 7.6, "x": 305, "y": 134 }],
  "highlights": [{ "from": 10.4, "to": 13, "x": 36, "y": 270, "width": 318, "height": 56 }]
}
```

- `top` is where the phone starts on the 1080 x 1350 picture: 336 under a two-line caption, 480 to 565 under a longer one. Text in a caption must end above it.
- `scroll` hides that many points of the screen's top, for the app's own bar. `x` and `y` come from `points.json`. `highlights` (optional) draw a box around something to read, from `mark`. A tap comes about 0.2 s before the shot it leads to.
- The voice is fixed in `script/feature_video/voice.py`. A paid voice needs Scott's yes.
