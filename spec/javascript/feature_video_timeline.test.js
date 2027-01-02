import { describe, expect, it } from "vitest"
import { problems, visibleText } from "../../script/feature_video/timeline.mjs"

const video = (changes = {}) => ({
  name: "Bite mode", tagline: "One tap per fish", end: 7, length: 10,
  lines: [{ at: 0.2, say: "The fish are biting." }, { at: 3, say: "One tap per fish." }],
  captions: [{ at: 0, text: "The fish are biting." }, { at: 3, text: "One tap per fish." }],
  shots: [{ at: 0, image: "spot", top: 480 }, { at: 3, image: "start", top: 336 }],
  taps: [{ at: 2.8, x: 305, y: 134 }],
  ...changes,
})
const spoken = [{ say: "The fish are biting.", seconds: 2 }, { say: "One tap per fish.", seconds: 2 }]
const screens = { spot: ["Lily Pad Cove", "Bite mode"], start: ["Largemouth Bass", "Bite mode"] }
const found = (changes, recorded = {}) => problems(video(changes), { spoken, screens, ...recorded })

describe("the feature video timeline", () => {
  it("accepts one that holds together", () => {
    expect(found()).toEqual([])
    expect(found({ taps: undefined })).toEqual([])
  })

  it("keeps the video to 30 seconds and the end card readable", () => {
    expect(found({ end: 27, length: 30 })).toEqual([])
    expect(found({ end: 27, length: 30.5 })).toEqual(["30.5 s long, the most is 30"])
    expect(found({ end: 7.6 })).toEqual(["the end card shows for less than 2.5 s"])
  })

  it("wants a picture and a caption from the first frame, in order", () => {
    expect(found({ captions: [{ at: 1, text: "Late" }] })).toEqual(["captions have to start at 0"])
    expect(found({ shots: [{ at: 0, image: "spot" }, { at: 4, image: "start" }, { at: 3, image: "spot" }] }))
      .toEqual(["shots are out of order"])
  })

  it("never lets two lines talk over each other, or the last one get cut off", () => {
    const long = [{ say: spoken[0].say, seconds: 2.9 }, { say: spoken[1].say, seconds: 7.1 }]
    expect(found({}, { spoken: long })).toEqual([
      "line 0 is spoken until 3.1 s, past 3 s", "line 1 is spoken until 10.1 s, past 10 s",
    ])
  })

  it("notices a line that changed after it was recorded", () => {
    const lines = [video().lines[0], { at: 3, say: "Two taps per fish." }]
    expect(found({ lines })).toEqual(["line 1 has no recording of these words: run bin/feature-video voice again"])
  })

  it("has the brand written the way the voice says it right", () => {
    const say = "That's Spot2Fish."
    expect(found({ lines: [{ at: 0, say }] }, { spoken: [{ say, seconds: 2 }] }))
      .toEqual(['line 0: write "Spot to Fish", the voice misreads Spot2Fish'])
  })

  it("keeps taps on the screen and before the end card", () => {
    expect(found({ taps: [{ at: 2, x: 400, y: 10 }, { at: 7, x: 10, y: 10 }] }))
      .toEqual(["tap at 2 s is off the screen", "tap at 7 s is behind the end card"])
  })

  it("keeps highlights on the screen and gone before the end card", () => {
    const box = { from: 3, to: 5, x: 20, y: 200, width: 300, height: 60 }
    expect(found({ highlights: [box] })).toEqual([])
    expect(found({ highlights: [{ ...box, width: 380 }, { ...box, to: 8 }] })).toEqual([
      "highlight at 3 s is off the screen", "highlight at 3 s has to end after it starts, before the end card",
    ])
  })

  it("refuses a screen whose text was never recorded, so no one could have read it", () => {
    expect(found({}, { screens: { spot: [] } }))
      .toEqual(["shot at 3 s: start was not taken with capture.mjs, so its text was not recorded"])
  })

  it("refuses made-up data that looks made up", () => {
    expect(found({}, { screens: { ...screens, start: ["Test spot 1", "Demo Angler", "Contest results"] } })).toEqual([
      'start shows "Test spot 1", which doesn\'t look like a real angler\'s data',
      'start shows "Demo Angler", which doesn\'t look like a real angler\'s data',
    ])
  })

  it("lists everything there is to read, once, and only from screens in the video", () => {
    expect(visibleText(video(), { ...screens, unused: ["Old take"] }))
      .toEqual(["Lily Pad Cove", "Bite mode", "Largemouth Bass"])
  })
})
