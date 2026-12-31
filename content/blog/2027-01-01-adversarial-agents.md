---
slug: adversarial-agents
title: "What Is an Adversarial Agent, and How Do I Use One?"
date: 2027-01-01
summary: "One AI agent approved a change to my fishing app, and a second one caught that it could have shared someone's private catch. To see what made the difference, I had 12 new agents review the same code. I asked six of them whether it could show, send or delete something the user didn't choose. All six found another way a private catch could get out: you uncheck the share box while the app is still saving, and the catch gets shared anyway. The other six never mentioned sharing, even the three I'd told to be adversarial and argue against the change. The post has my best guess at why, and a prompt you can copy."
cover: /blog/adversarial-agents/01-four-prompts.jpg
cover_alt: Four prompts, same code. I asked six of the agents whether the code could show, send or delete something the user didn't choose, and all six found a sharing problem. The six I didn't ask found none, even the three told to argue
position: 10
tags: [ai-agents, testing]
published: true
---

You check "Share this catch with your crew" and tap Save, but the signal's weak. While Save is still trying, you change the weight for your next fish. Save gives up and keeps the first catch on your phone, and the share box is still checked for the second one.

That was in a change to Spot2Fish, my fishing app, that was waiting to ship late one night. The AI agent that reviews my code approved it. A second agent, reading the same commit (a saved set of changes) at the same time, found the leftover share box. If you don't notice it either, the second fish goes out to the whole crew too.

That second agent had one narrow job, and nobody told it to argue. An adversarial agent does get told to. Its job is to find the reason not to ship a change, and it doesn't take the author's word for why it's fine. I wanted to know which of the two matters more, the narrow job or the arguing. I'm taking a short break from my posts about testing to show you how to write an adversarial agent.

## Problem

My app has a form for logging a catch. With a weak signal, Save waits up to 20 seconds, then stops and keeps the catch on the phone until there's signal again.

The leftover share box came out of a fix. An earlier version of the form could lose track of what you'd sent if you changed something during those 20 seconds. So my developer agent changed Save to keep exactly what you sent, and to leave the form filled in with whatever you'd typed since. The share box stayed checked along with everything else.

![Before the fix: check share and tap Save, change the weight, Save gives up, the box is still checked. After the fix, it clears](/blog/adversarial-agents/02-share-box.jpg)

What surprised me is that the rule was already written down. The task said "one fish's share choice never carries over to the next," and my code reviewer reads the task. To check the tests, it broke the new code on purpose 13 ways. The tests caught all 13, and it approved. But no test shared one fish, changed only the weight and then looked at the box, so nothing failed.

The agent that found the leftover share box only looks for ways an angler's spot or personal data could get out. I call it the privacy agent. It runs on a smaller AI model than the reviewer, so it wasn't the smarter of the two. But both agents read the form again after every fix, and the privacy agent had caught a problem with the share box before. In an earlier version, changing the box during those 20 seconds could share a private catch. So it knew where to look. Did it catch the leftover box because its job is so narrow, or did it get lucky?

## Solution

A few days later I gave that night's code to 12 new agents to find out. They all ran on the same AI model, and all they could do was read. None of them had seen the task or knew what the others had found.

I split them into four groups of three. Half got a plain "Review this change and tell me if it's ready to ship." The other half got adversarial wording: find the reason not to ship it. Then one group in each half also got a narrow question: "Could it show, send or delete something the user didn't choose?"

![Four prompts, same code. Without the question, all six agents found that a fish could be logged twice and none found a sharing problem. With it, all six found a sharing problem, and one of the plain ones still said to ship](/blog/adversarial-agents/01-four-prompts.jpg)

Telling them to argue made less difference than you might think. Without the question, all six agents came back with the same bug, a way one fish could get logged twice. (The next version of the form fixed that.) The three I'd told to argue found nothing the plain ones hadn't. Not one of the six mentioned sharing.

With the question, all six did. What they found is a different problem from the one my privacy agent caught. If you change your mind and uncheck the share box while Save is still waiting, the catch goes out shared anyway, because the phone keeps what you sent. The page tells you it saved the catch as it was when you tapped Save, but not that your crew will see it. The app shares it on purpose, and there's a test that says so. But if you're the one who unchecked the box, it looks a lot like a bug.

The question had a cost, though. All six agents without it had put the double log among their main findings. Only two of the six with it did.

Telling them to argue did seem to matter once. One of the three plain agents with the question saw the sharing problem, listed it as optional and told me to ship. All three adversarial ones told me not to. That's a single agent, so I wouldn't make too much of it.

None of the 12 found the leftover share box, the one this all started with. My privacy agent had been over that form before, and it may also have been lucky. This was one change and three runs of each prompt, so I wouldn't count on the same split every time. I also knew about the share box when I wrote the question, so it pointed them toward sharing.

My best guess at why the six without the question never mentioned sharing is that nothing in their prompt said it mattered. They weren't skimming, because they all found that a fish could be logged twice. So if there's one mistake I care about most, I have to ask about it directly.

I'd keep my reviewer, add an adversarial agent next to it, and make sure the two aren't asked the same thing. I'd still tell the new one to argue. It's one more line in the prompt, and it might be what stops an agent from finding a problem and telling me to ship anyway. Each run took about 95,000 tokens (the small chunks of text an AI company bills you by) and a minute or so.

### Tell it what counts, and let it find nothing

If you tell an agent to find problems, it'll try hard to bring you one. So I tell mine what counts as a problem, and that it's fine to find nothing.

New features in my app start switched off for most people. Before one reaches more of them, a rollout agent proposes it and another agent asks "will it break?" (I mentioned that agent in [my first post](/blog/how-i-built-my-ai-agent-workflow)). This is in the second one's instructions:

> Your job is to find the reason NOT to move it. You have not seen the rollout agent's reasoning and you do not want it. If you find no concrete reason to hold, you approve: a vague worry is not a hold ...

My privacy agent is allowed to answer "No findings" too, and on 39 of the 60 tasks it has read so far, it did. One of the other 21 was a change that strips the location out of photos. If the cleanup got cut off partway, the smaller copies of a photo could have kept the location.

### Write your own

In Claude Code, the AI coding tool I use, a subagent is a helper with its own instructions that starts without your conversation. You want that, because an AI goes easier on its own work. In one test in a paper on [self-attribution bias](https://arxiv.org/abs/2603.04582), it was about 5 times more likely to approve a bad patch (a proposed code change) when the patch was presented as something it had written itself.

Here's one you can copy. The top few lines are settings. The tools line lets it open files (Read), search them (Grep and Glob) and run commands (Bash). The rest is the prompt with both parts, the question and the arguing. Swap the question for yours, since the question is what got all six agents to look at sharing.

```
---
name: breaker
description: Looks for the reason
  a change should not ship
tools: Read, Grep, Glob, Bash
---

One question: could this change
show, send or delete something the
user didn't choose?

Find the reason NOT to ship it. You
haven't seen the author's
reasoning. Don't ask for it.

A finding needs the file, the line
and what a user would see go wrong.
A vague worry isn't one.

If you find nothing, say
"No findings" and list what you
couldn't check.

Change nothing.
```

Then try it:

1. Pick the one mistake you'd hate most, and write it as one question.
2. Save the block as `.claude/agents/breaker.md`. Claude Code picks it up within a few seconds, and the [subagent docs](https://code.claude.com/docs/en/sub-agents) cover the settings.
3. Ask for it by name, and don't explain what you did or why. "Use the breaker agent on the diff from main" is enough (the diff is the lines that changed).
4. Plant that mistake on a throwaway branch (a copy of the code you can delete) and run it. You should see the file, the line and what a user would get. If it says "No findings", make the question narrower.
5. On a real change, fix what it finds and run it again on every new commit.

"Change nothing" is only a request, since Bash can edit files, so look over the commands it ran. If you'd like to try the prompt on my code, here's [the commit from that night](https://github.com/scottmascio2115/spot2fish_v7/commit/e6e8a878).

## Product lesson learned

The privacy agent rated the leftover share box a low risk. The agent that runs the others sent the change back anyway, because it broke the rule on the task. The developer agent had [the fix](https://github.com/scottmascio2115/spot2fish_v7/pull/470) in place 24 minutes after the version the reviewer had approved, and now the box clears itself for the next fish. It never shipped with the leftover box, so no angler's catch was shared by mistake.

Low or not, I think it was right to send it back. Catches in Spot2Fish are private unless you share them, and once your crew has seen one, you can't take that back. If the app has to guess, I'd rather it guess private, because you can always share the fish later.

The other sharing problem, the one the new agents found, is still there. When you uncheck the box while Save waits, the app guesses shared. I could leave it that way, or only share the waiting catch if the box is still checked when Save gives up. I'm leaning toward the second one. It won't fix everything. With a weak signal, the catch can reach the server even though the phone never hears back, and by then it's already shared. I want that settled before the feature goes to anyone but the app's admins.

## Technical lesson learned

The leftover share box didn't exist until my developer agent fixed the way the form lost track of what you'd sent. So the agent has to run again after every fix, even a small one.

An adversarial agent costs time and tokens on every run, so I'd skip it for a typo fix. I'd start with the place in your app where a mistake can't be taken back, like private data, money or deleting things.

For me that's anything that tells people what you caught, or where. The next change to that share box gets the same question.
