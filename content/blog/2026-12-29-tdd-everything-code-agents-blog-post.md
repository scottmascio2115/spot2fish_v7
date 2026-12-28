---
slug: tdd-everything-code-agents-blog-post
title: "TDD Everything Part 1: Can You Trust the Tests Your AI Agents Write?"
date: 2026-12-29
summary: My AI agents write the code and the tests, so I needed to know if those tests would notice a mistake. Now an agent breaks my code on purpose once a week to find out. On its first run, 11 of 40 breaks got past them, and eight of those were real gaps.
cover: /blog/tdd-everything-code-agents-blog-post/01-mutation-testing.jpg
cover_alt: Diagram of mutation testing on one line of code, with the agent's first run, where 11 of 40 mutants survived
position: 6
tags: [tdd, testing, ai-agents]
published: true
---

Spot2Fish, my fishing app, strips the GPS location out of every photo you upload, because anglers don't give away their spots. Last week, right after I'd pointed my agents at the test suite (that's where [my last post](/blog/agents-write-github-checks) ended), one of them noticed what happens when that step fails. The app would keep the photo with the location still in it, send me an alert, and leave it that way until I ran a script by hand. There was already a test for that case, and it was passing.

So an agent fixed it. Now a background job goes back and cleans the photo, and the fix came with new tests, all green. Then on Monday I had another agent break that fix on purpose, one small mistake at a time. One of those mistakes handed the job the wrong ID, so it would have cleaned some other photo, or nothing at all, and left the location where it was. The tests for that code all still passed.

## Problem

My agents write the code and they write the tests, and I've now seen that go wrong in two ways.

The first is that the code and its test agree on the wrong thing. The code kept the photo, the test said to keep the photo, and neither one asked how long the location would stay there. You only find that by reading.

The second is a test that looks right and wouldn't notice if the code broke. That one is harder to see, because there's nothing wrong with the code yet, and with agents writing this many tests, nobody is going to check each one by hand.

Coverage won't show it either. The file with that fix had 100% line coverage. All that means is that every line ran while the tests were running.

The test for the photo job even checked the ID. A photo has two of them in my database, one for the file and one for the record that attaches it to a post, and the job needs the first. In a nearly empty test database, both happened to be the same number, so the test was comparing the right thing and couldn't tell it from the wrong one. Whether anything failed came down to which other tests had run first.

## Solution

The question I ask about a test now is whether it fails when I break the thing it's testing.

For new code, test-driven development (TDD) gets you part of the way. You write the test first, watch it fail because the code isn't there yet, and then write the code. My developer agent has to work that way, and it commits the failing tests on their own so I can check. The photo fix was written that way too, and the wrong ID still got past its tests. They'd failed when there was no job at all, which didn't tell me they'd fail if the job got the wrong photo.

For tests you already have, you do the breaking yourself. Say a limit is written as `if count >= 5`. Change it to `count > 5`, so people get one more than they should, and run the tests. If they all pass, you've found a bug your tests would let through. When a script does that over and over, it's called mutation testing. Each broken copy is a mutant, and it's either "killed" by a failing test or it "survived".

![Mutation testing on if count >= 5: a failing test kills a mutant, all passing means a gap. The agent's first run: 11 of 40 survived](/blog/tdd-everything-code-agents-blog-post/01-mutation-testing.jpg)

Mutation testing has been around for decades, and I think it matters more now that agents write so many of the tests. Agents can add tests faster than anybody can review them, and this is the one check I know of that tells me if those tests do anything.

It's worth doing once by hand, to get a feel for it. Spot2Fish has a setting for how many seconds background jobs get to finish when the app restarts, normally 15. It was read with Ruby's `to_i`, which turns something like `abc` into zero, so a typo there would have cut off whatever job was running on every deploy. This is a short version of the fix, with its test:

```ruby
def shutdown_seconds(value)
  Integer(value.to_s, 10,
    exception: false) || 15
end

RSpec.describe 'shutdown timeout' do
  {
    'abc' => 15,
    '' => 15,
    nil => 15,
    '30' => 30
  }.each do |value, seconds|
    it "reads #{value.inspect}" do
      expect(shutdown_seconds(value))
        .to eq(seconds)
    end
  end
end
```

Save it as `timeout_spec.rb`, run it with `rspec timeout_spec.rb`, and all four pass. Now break it. Change the body of the method to `value.to_i` and the first three fail with "expected: 15, got: 0". Then change it to just `15`. Those three pass again, even though the setting isn't being read at all, and only the `'30'` case notices. My first draft of this example didn't have that case.

### Give the job to an agent

I wasn't going to do that by hand for a whole app, so I split the work between a script and an agent.

The script does the breaking. It changes one line, runs the tests, writes down whether any of them failed, puts the line back and moves on to the next change. In Spot2Fish it already runs every night on some of the files where a mistake could leak a spot or run up my AI bill.

What you get at the end is a list of changes that no test caught, and somebody has to go through it. Some of them are harmless. The rest mean a test is missing, and you still have to figure out which test and write it. I'd never keep up with that, so it's the agent's job. Once a week it picks a file the nightly script doesn't cover yet, runs the script on it and works through the list. For each change it either writes the missing test or explains why the change is harmless, and then the file joins the nightly run. It isn't allowed to touch the app's code, and I'm the one who merges.

It ran for the first time on Monday, on the code that handles photo uploads. The script made 40 changes, and my tests missed 11 of them. Three were harmless. The other eight were real gaps. Some of those were small, like the wording of a log line, and the worst was the one I started with, where the cleanup job gets the wrong ID. My code was right the whole time, but if somebody had broken it in any of those eight ways, the tests for that file could still have passed.

The agent wrote six new tests, and now all eight get caught. The test for the wrong ID makes sure the photo's two IDs are different numbers, so mixing them up makes it fail.

If agents write your tests, I'd set one of these up this week. In Claude Code you can type `/schedule` ([here's how that works](https://code.claude.com/docs/en/routines)) and give it something like this:

```
Every Saturday at 7 AM:

If last week's pull request is
still open, stop and tell me.

Read mutation-log.md, or start it
if it isn't there. Pick one file
that isn't in it, where a mistake
would hurt a user. Run a mutation
testing tool on that file only.

For each mutant that survives:
- Write a test that passes on the
  real code, fails on the mutant.
- If the change can't matter, say
  why in one sentence.
- If the real code is wrong, stop
  and tell me.

Change only tests and the log.
Never delete or loosen a test. Add
the file to the log, then open a
pull request with how many survived
and the worst one in plain words.
```

Add a tool for your language to your project first, so the scheduled run has it too, and try it once yourself. There's [Stryker](https://stryker-mutator.io/) for JavaScript, [mutmut](https://github.com/boxed/mutmut) for Python, [PIT](https://pitest.org/) for Java and [mutant](https://github.com/mbj/mutant) for Ruby (check its license if your code isn't open source). Mine is a small script of my own. Stick to one file at a time, because every mutant is another test run. That first run took my agent 7 minutes and about 110,000 tokens, for a file of 113 lines.

The merge stays with me. The agent gets to say which survivors can't matter, and calling one harmless is also the easy way to be done with it, so each of those needs a reason I can check. It's the same with these posts. They're Markdown files next to the code, with their own tests, like one that fails if I tell you to run a script that isn't in my repo. Nothing goes out until I've read it and approved it. I hold every post to the same template and tone, so they all sound like me.

## Product lesson learned

The new job tries to clean a photo up to five times over about six minutes. If all five fail, the photo stays up with the location in it until I deal with the alert. I could have the app refuse those photos instead, but then somebody loses their fish picture to a bug in my code. That's a decision about what people would rather lose, and I don't think a test can make it for me.

## Technical lesson learned

Mutation testing wouldn't have found the original bug, the one where the photo kept its location. The code and its test agreed with each other, so the tests could have caught every single break and the bug would still be there. I still want the code read, by me or by an agent that didn't write it. The weekly run only tells me if the tests would hold on to what we've already gotten right.

You don't need the agent to find out where you stand today:

1. Pick a line your tests cover where a mistake would hurt, like a permission check or a limit.
2. Break it and run the tests.
3. If they stay green, write the test that goes red, and then put the line back.
4. If that happened on your first try, schedule the agent.

I've only broken files in my own repo so far. The app runs on a small server I rent from Heroku, and I had no idea how many anglers it could handle. In Part 2 I put a copy of the app under load to find out where it gives in.
