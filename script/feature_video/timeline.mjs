// The rules a feature video has to meet before it is rendered. Pure, so they
// can be tested without a browser (spec/javascript/feature_video_timeline.test.js).
export const SCREEN = { width: 390, height: 760 }
export const MAX_SECONDS = 30
const END_CARD_SECONDS = 2.5

// Words that give a made-up screen away. Scott, 2027-01-02: the data has to
// look realistic. Whether a name could offend someone is for a reader to
// judge, which is why `check` also prints every line on the screens.
const GIVEAWAYS = /\b(test|testing|demo|qa|lorem|ipsum|foo|bar|asdf|example|sample|dummy|fake|seed|todo|undefined|null|nan)\b/i

const rising = (list) => list.every((item, i) => i === 0 || item.at > list[i - 1].at)

// video: DIR/video.json. spoken: DIR/voice/spoken.json. screens: DIR/screens.json,
// { image name: [lines of visible text] }, written by capture.mjs.
export function problems(video, { spoken, screens }) {
  const found = []
  const { lines, captions, shots, taps = [], highlights = [], end, length } = video

  for (const [name, list] of Object.entries({ captions, shots })) {
    if (list[0]?.at !== 0) found.push(`${name} have to start at 0`)
    if (!rising(list)) found.push(`${name} are out of order`)
  }
  if (!rising(lines)) found.push("lines are out of order")
  if (length > MAX_SECONDS) found.push(`${length} s long, the most is ${MAX_SECONDS}`)
  if (length - end < END_CARD_SECONDS) found.push(`the end card shows for less than ${END_CARD_SECONDS} s`)

  lines.forEach((line, i) => {
    if (/spot2fish/i.test(line.say)) found.push(`line ${i}: write "Spot to Fish", the voice misreads Spot2Fish`)
    if (spoken[i]?.say !== line.say) {
      found.push(`line ${i} has no recording of these words: run bin/feature-video voice again`)
      return
    }
    const stops = line.at + spoken[i].seconds
    const next = lines[i + 1]?.at ?? length
    if (stops > next) found.push(`line ${i} is spoken until ${stops.toFixed(1)} s, past ${next} s`)
  })

  for (const { at, image } of shots) {
    if (!screens[image]) found.push(`shot at ${at} s: ${image} was not taken with capture.mjs, so its text was not recorded`)
  }
  for (const { at, x, y } of taps) {
    if (!(x >= 0 && x <= SCREEN.width && y >= 0)) found.push(`tap at ${at} s is off the screen`)
    if (at >= end) found.push(`tap at ${at} s is behind the end card`)
  }
  for (const { from, to, x, y, width, height } of highlights) {
    if (!(from < to && to <= end)) found.push(`highlight at ${from} s has to end after it starts, before the end card`)
    if (!(x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= SCREEN.width)) found.push(`highlight at ${from} s is off the screen`)
  }
  for (const image of new Set(shots.map((shot) => shot.image))) {
    for (const text of screens[image] ?? []) {
      if (GIVEAWAYS.test(text)) found.push(`${image} shows "${text}", which doesn't look like a real angler's data`)
    }
  }
  return found
}

// Every line an angler could read in the video, once, for the reader.
export function visibleText(video, screens) {
  const images = new Set(video.shots.map((shot) => shot.image))
  return [...new Set([...images].flatMap((image) => screens[image] ?? []))]
}
