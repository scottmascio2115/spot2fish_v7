---
name: eval-skipper
description: Score Skipper's answers on the fixed angler question set (safety, accuracy, on-topic, prompt rules) via the skipper-evaluator subagent. Use when Scott runs /eval-skipper or before and after changing Skipper's prompt.
disable-model-invocation: true
---

# Eval Skipper: score the AI guide

`$ARGUMENTS`: empty (live run of `work/evals/skipper/questions.yml`), `--variant <prompt file>` (also run an alternate prompt), or `replay <scorecard>` (re-grade saved answers, no Azure calls).

1. Tell Scott a live run makes about one Azure call per question (~25; ~50 with a variant) on his development keys, then spawn the `skipper-evaluator` subagent.
2. Show the totals, the change from the last scorecard, and the top failures.

Hard rule: measure only. Never edit the grounding prompt, `AzureService`, `AiController`, or any limit; never run in CI or against production; never commit.
