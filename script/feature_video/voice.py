"""Narration for a feature video: bin/feature-video voice DIR."""
import json
import os
import sys

import soundfile
from kokoro_onnx import Kokoro

VOICE = "af_heart"  # Scott's pick, 2027-01-02. Every feature video uses it.

folder, tools = sys.argv[1:3]
with open(os.path.join(folder, "video.json"), encoding="utf-8") as file:
    lines = json.load(file)["lines"]

kokoro = Kokoro(os.path.join(tools, "kokoro-v1.0.onnx"), os.path.join(tools, "voices-v1.0.bin"))
out = os.path.join(folder, "voice")
os.makedirs(out, exist_ok=True)
spoken = []
for i, line in enumerate(lines):
    audio, rate = kokoro.create(line["say"], voice=VOICE, speed=1.0, lang="en-us")
    soundfile.write(os.path.join(out, f"{i}.wav"), audio, rate)
    spoken.append({"say": line["say"], "seconds": round(len(audio) / rate, 2)})
    print(f"{i}  at {line['at']:>5}  lasts {spoken[-1]['seconds']:>5}  {line['say']}")
with open(os.path.join(out, "spoken.json"), "w", encoding="utf-8") as file:
    json.dump(spoken, file, indent=1)
