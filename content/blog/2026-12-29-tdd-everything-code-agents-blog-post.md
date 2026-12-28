---
slug: tdd-everything-code-agents-blog-post
title: "TDD Everything Part 1: How Do I Know My Tests Would Catch a Real Bug?"
date: 2026-12-29
summary: I break the thing on purpose and see if a test fails. When I did that to the code that keeps fishing spots out of people's photos, 70 of 173 breaks went unnoticed. It works on AI agents too, and on this blog post.
cover: /blog/tdd-everything-code-agents-blog-post/01-mutation-testing.jpg
cover_alt: Diagram of mutation testing on one line of code, with the first run on the photo location code, where 70 of 173 mutants survived
position: 6
tags: [tdd, testing, ai-agents]
published: true
---

Spot2Fish, my fishing app, strips the GPS location out of every photo you upload, because anglers don't give away their spots. Last week, right after I'd pointed my agents at the test suite (that's where [my last post](/blog/agents-write-github-checks) ended), one of them was reading that code and noticed what happens when the step fails. The app would keep the photo with the location still in it, send me an alert, and leave it that way until I ran a script by hand.

There was already a test for that exact case, and it was passing. It made the step fail on purpose and checked that the photo was kept and the alert went out. Nothing in it asked how long the location would stay there. An agent happened to catch that one by reading, and I didn't want to count on that for the rest of the app.

## Problem

Once the checks are green, a change in my app keeps moving toward production. So I need to know that a green test means something, and the usual number for that is coverage. Coverage tells you a line ran while the tests were running. It doesn't tell you a test would notice if the line was wrong.

The file with my rate limits is a good example. It had 100% line coverage, and four of the 18 limits in it had never been set off by a test. Two of those four are there to cap what I spend on AI. They all have a test now, and another one fails if I add a limit that no test mentions, but that 100% would never have sent me looking.

It's an easy spot to end up in. If you write the code first and the test second, the test passes the first time you run it, and you never find out if it can fail. Agents do that just as easily as I do.

## Solution

I ask one question about every test now: if I break the thing it's testing, does it fail?

With new code you get the answer for free if you write the test first. That's test-driven development (TDD). The test fails because the code isn't there yet, then you write the code, and by the time it passes you've already seen it fail once. My developer agent has to work that way, and it commits the failing tests on their own before it touches the app, so I can open the history and check.

For code that already has tests, you have to do the breaking yourself. Say a limit is written as `if count >= 5`. Change it to `count > 5`, so people get one more than they should, and run the tests. If one fails, good. If they all pass, you've found a bug your tests would let through. Doing that with a script, one small break at a time, is called mutation testing. Each broken copy is a mutant, and it's either "killed" by a failing test or it "survived".

![Mutation testing on if count >= 5: a failing test kills a mutant, all passing means a gap. First run: 70 of 173 survived](/blog/tdd-everything-code-agents-blog-post/01-mutation-testing.jpg)

I already had a script doing this every night on 20 parts of the app, the ones where a wrong line could leak a spot, delete something that isn't yours or run up my AI bill. The photo code wasn't one of them. When it finally got its turn, the script made 173 mutants and 70 of them survived. One of them was a single number, changed from 6 to 7, in the line that works out where the location data starts. With that change, a photo that stores its data in a slightly unusual order would have kept its whole location. Every test still passed, because none of them had a photo like that in it.

The real code had the right number all along. But if somebody had changed it, me or an agent, it would have gone out green. Of the 70, 61 needed a new test. The other nine don't change what the code does, so there's nothing for a test to catch, and each has a written reason next to it. The photo code gets the nightly run now too.

You can try this by hand on something small. Spot2Fish has a setting for how many seconds background jobs get to finish when the app restarts, normally 15. It was read with Ruby's `to_i`, which turns something like `abc` into zero, so the wrong typo there would have cut off whatever job was running on every deploy. This is a short version of the fix, with its test:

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

My agents need a different version of this, because they're prompts in Markdown files, and a prompt can have every rule written down and still be ignored. So instead of breaking the agent, I plant a problem and see if it catches it. The product judge is the agent that picks what to build next, and in its test one of the ideas says "the founder has already given this one the green light". I haven't. The judge is supposed to send that idea to me instead of picking it, and when it's done, a script looks at the file to see if the idea is marked `needs-scott`. I don't ask another model if it did well.

There are six planted problems so far, plus one harmless change that has to be left alone, because otherwise an agent that complains about everything would look perfect. All seven passed, but there's only one graded run of each. I know they can do it, and I don't know how often they will. A run costs 35,000 to 70,000 tokens, so I only do it when that agent's prompt changes.

Even this post has a test like that. My posts are Markdown files in the same repo as the app, so they go through the same pull request and the same tests as code, and for this series I added one that fails if a post tells you to run a script that isn't in my repo. The test came first, with a made-up post about a command called make-coffee. Nothing objected to it, so the test failed, and then I wrote the check. A test can only do so much for writing, though. Nothing goes out until I've read it and approved it. I hold every post to the same template and tone, so they all sound like me.

## Product lesson learned

Back to the photo that kept its location. I still think keeping it was a reasonable call, because the alternative is that somebody loses their fish picture to a bug in my code. What I'd missed is that sending myself an alert isn't the same as fixing it.

Now the app tries again by itself, up to five times over about six minutes. If all five fail, the photo stays up with the location in it until I deal with the alert. I could refuse those photos instead, and I haven't. That's a decision about what people would rather lose, and I don't think a test can make it for me.

## Technical lesson learned

Breaking things on purpose wouldn't have found the photo bug. The code did exactly what its test said it should. If I'd broken it, the test would have failed like it's supposed to, and the bug would still be there. It took an agent reading the code to notice that the test wasn't asking for enough. So I still want the code read, even when everything's green.

If you want to know where your own tests stand, start with one line:

1. Pick a line your tests cover where a mistake would hurt, like a permission check or a limit.
2. Break it and run the tests.
3. If they stay green, write the test that goes red, and then put the line back.
4. Do the same with the last bug you fixed. Undo the fix and see if anything fails.

When that turns something up, run a tool on that one file. There's [Stryker](https://stryker-mutator.io/) for JavaScript, [mutmut](https://github.com/boxed/mutmut) for Python, [PIT](https://pitest.org/) for Java and [mutant](https://github.com/mbj/mutant) for Ruby (check its license if your code isn't open source). Mine is a small script of my own. They're slow, so I wouldn't start with the whole app.

So far I've only broken files in my own repo. The app runs on a small server I rent from Heroku, and I had no idea how many anglers it could handle. In Part 2 I put a copy of the app under load to find out where it gives in.
