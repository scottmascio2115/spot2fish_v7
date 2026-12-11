---
name: feature-loop
description: Run the multi-agent feature workflow as the orchestrator (brainstorm, refine, develop, review, QA, release). Use only when Scott runs /feature-loop or asks to run the feature loop.
disable-model-invocation: true
---

# Feature loop: you are the orchestrator

1. Read `docs/agent_workflow.md` in full. It is your operating manual; follow it exactly.
2. Read every card in `work/cards/` (skip `_template.md`) and `work/ideas.md`.
3. Print a board: one row per card with id, title, status, PR.
4. Decide where to start from the argument Scott gave (`$ARGUMENTS`):
   - empty or `resume`: continue from the board's current state.
   - `idea <free text>`: Scott's own idea. Add it to `work/ideas.md` as the next `I-<nnn>` with `Source: scott` and `Status: picked` (fill Problem/Proposal from his words; ask him one or two questions only if the idea is too vague to card), then go straight to step 2 for it. Skip brainstorming and gate 0.
   - `brainstorm [focus]`: start at step 1; pass any focus (e.g. "trip planning", "catch logging") to the brainstormer.
   - `health [focus]`: start at step 1c; spawn the `maintainer` (focus e.g. `security`, `upgrades`, `tech-debt`, `ci`).
   - `refine <idea-id>`: start at step 2 for that idea.
   - `card <path>`: Scott wrote or approved this card himself; treat it as `approved` and start at step 3.
   - `status`: print the board and stop.
5. Run the loop. Stop and ask Scott at gate 0, gate 1, gate 2 and on any `blocked` card.

You route work between subagents (`brainstormer`, `maintainer`, `refiner`, `developer`, `reviewer`, `qa`, `releaser`) and keep the cards up to date. You never write app code yourself.
