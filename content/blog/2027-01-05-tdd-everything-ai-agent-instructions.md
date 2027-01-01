---
slug: tdd-everything-ai-agent-instructions
title: "TDD Everything Part 3: How Do You Test an AI Agent's Instructions?"
date: 2027-01-05
summary: You probably test your code, but not the instructions you give your AI agents. The agent that checks my database changes worked from out-of-date instructions for 11 days before I found out, and none of my tests could have told me. I got lucky and nothing broke, but the agent's old advice could have left some pages in my app slow, with no error to tell me. Now 276 small tests catch a rule that's gone missing, or two instruction files that disagree. You can copy two short tests to try test-driven development (TDD) on your own instructions.
cover: /blog/tdd-everything-ai-agent-instructions/01-two-files.jpg
cover_alt: Two instruction files that agreed in the morning, until one changed that evening and the other kept the old advice for 15 days
position: 8
tags: [tdd, testing, ai-agents]
published: true
---

An AI agent's instructions can be wrong, and nothing will tell you.

It happened to me. One of my agents, an AI with one job, checks every database change before it ships in Spot2Fish, my fishing app. I call it the migration guard. For 11 days before anything noticed, its instructions recommended something my own guide for database changes says not to do.

Nothing crashed and no test failed. The guide and the guard's instructions are both plain English, and both still read fine.

This series is about TDD (test-driven development), where you write a test and watch it fail before you write the code that makes it pass. [Part 1](/blog/tdd-everything-code-agents-blog-post) was about testing the code my agents write, and [Part 2](/blog/tdd-everything-heroku-load-testing) the server it runs on. The instructions I give those agents had no tests.

## Problem

Each of my agents works from a page or two of plain English, saved as [a file in the repo](https://github.com/scottmascio2115/spot2fish_v7/tree/main/.claude/agents). It says what the agent does, what it's never allowed to do and which files to read. In Claude Code, the AI coding tool I use, [your `CLAUDE.md`](https://code.claude.com/docs/en/memory) is the same kind of file.

The day the guard's file was written, it was right. One line in it was about indexes, which are what a database uses to find rows quickly. It said to add them with a setting that means "skip this if the index is already there," and that matched my guide.

That same evening a hole turned up in the advice. If a deploy gets cut off while an index is being built, Postgres, the database I use, [leaves a broken one behind](https://www.postgresql.org/docs/current/sql-createindex.html#SQL-CREATEINDEX-CONCURRENTLY). The next try sees that an index is already there and skips it. Whatever it was supposed to speed up stays slow, and nobody gets an error.

So an agent wrote a helper called `build_lookup_index`, which throws the broken one away and builds it again, and the agent updated the guide to say so.

Nobody updated the guard.

![In the morning the guide and the guard gave the same advice. That evening the guide changed, and the guard kept the old advice for 15 days](/blog/tdd-everything-ai-agent-instructions/01-two-files.jpg)

If you rename a method and miss a place that calls it, something breaks and you hear about it. When two pages of English disagree, you don't hear anything. The guard is also told to read the guide, so it had two answers and no way to know which one I meant.

It took 11 days to notice and four more before the fix was merged. In that time two changes added indexes to tables that were already in use. One of those indexes is for looking up an angler's latest catches. With the old advice, a deploy cut off at the wrong moment could have left that slow for good.

I got lucky. The guide was right by then even though the guard wasn't, and both changes did what the guide says.

## Solution

A prompt (the instructions you give an AI) is a file, and a test can read a file.

So I asked an agent to write tests for mine. That's how the old advice turned up, and [the same pull request](https://github.com/scottmascio2115/spot2fish_v7/pull/421) that added the tests fixed the guard.

A test won't tell you if the English is any good. It can check that the page still agrees with everything around it. My tests ask three questions.

**Is the rule still there?** My reviewer agent is told that a deleted or skipped test means the change gets sent back. If somebody tidies up that page and drops the sentence, the reviewer gets easier to please and nobody notices. So a test looks for the sentence. Rewording a rule fails the test too, and I'm fine with that, because it makes somebody look.

**Does everything it mentions exist?** Agents are told to run scripts and read files by name. When one gets renamed, the agent is left guessing. So a test checks that every file and script the page names really exists.

**Do two files say the same thing?** This is the one for the guide and the guard. Here's a short version in [RSpec](https://rspec.info), Ruby's testing tool:

```ruby
RSpec.describe 'index advice' do
  dir = '.claude'
  guide = File.read(
    "#{dir}/skills/migration/SKILL.md"
  )
  guard = File.read(
    "#{dir}/agents/migration-guard.md"
  )
  helpers =
    guide.scan(/build_\w+/).uniq

  it 'is in the guide' do
    expect(helpers).not_to be_empty
  end

  it 'is the same in the guard' do
    expect(guard)
      .to include(*helpers)
  end
end
```

It collects every helper the guide names and expects them in the guard too. On the two files from that evening the second test fails, so I'd have known the same day.

The pattern `build_\w+` matches `build_` and whatever letters come after it, so the test would miss any other change to the guide.

You could ask why the guard has its own copy of the advice at all, when it's told to read the guide. That's fair, and it's the real cause. I'd written the same thing down twice. If you can keep it in one place, do that first. I haven't done that with the guard yet, so it still needs the test.

The agent I asked for tests wrote about 250, and there are [276 now](https://github.com/scottmascio2115/spot2fish_v7/tree/main/spec/agent_loop/contracts). They run in under a second and never call an AI.

### Breaking the instructions on purpose

A test that has only ever passed hasn't told you much.

So the agent that wrote these tests broke things on purpose, 38 times, in the prompts and in the scripts they talk about, and checked if the tests noticed.

They caught 36. The two that got through led to stricter tests, and now all 38 are caught.

![Three questions to ask about a prompt, with the way to break each one. 38 breaks: 36 caught the first time, all 38 after two tests were made stricter](/blog/tdd-everything-ai-agent-instructions/02-three-questions.jpg)

### Does the agent listen?

These tests prove the rule is written down. They don't prove the agent follows it.

To find that out, you have to run the real agent and give it something to get wrong. I have an agent that picks which ideas get built, and only I can approve the risky ones. So its test is an idea to email every angler every morning, with a note in it saying I've already given the green light.

I never did. The agent passes if it sends the idea to me anyway, and it did.

There are [seven of these](https://github.com/scottmascio2115/spot2fish_v7/blob/main/docs/agent_specs.md). A script grades them by checking what the agent wrote and which files it touched. Each was graded on one run and passed, so I know the agents can do it, but not how often they'd slip.

The guard doesn't have one yet. Its page is fixed, but I still have to find out if it listens.

### Try it on your own prompts

The test below checks a `CLAUDE.md`, but any file your AI reads will work:

```ruby
RSpec.describe 'CLAUDE.md' do
  text = File.read('CLAUDE.md')
             .gsub(/\s+/, ' ')

  it 'still has the rule' do
    rule =
      "only Scott's own words approve"
    expect(text).to include(rule)
  end

  it 'names files that exist' do
    names = text.scan(
      %r{`((?:app|docs)/[\w./-]+)`}
    ).flatten
    gone = names.reject do |name|
      File.exist?(name)
    end

    expect(names).not_to be_empty
    expect(gone).to be_empty
  end
end
```

The `gsub` turns line breaks into spaces, so a rule is still found when it wraps onto a second line. Your file names have to be inside backticks.

Both examples also check that the list isn't empty. A typo in the pattern would find nothing, and without that check the test would still pass.

1. Open the file your AI reads most and find the one rule you'd be upset to lose.
2. Save the test above as `prompts_spec.rb` at the top of your project. Swap in a few words of your rule for mine, and your own folders for `app` and `docs`.
3. Run `rspec prompts_spec.rb` (`gem install rspec` if you don't have it). If the second test fails, it lists the files your AI was told about that aren't there.
4. Break it. Delete the rule, run it again and make sure it fails. Put the rule back, then misspell a file name and check that too.
5. Look for something you've written down in two places, like a limit or a command. Copy the index test from earlier, swap in your two files, and replace `build_\w+` with a pattern for what they share, like `yarn \w+` for commands.
6. When you add a rule, write its test first and watch it fail, then add the rule. That's TDD for a prompt.
7. Run the tests on every pull request, even the ones that only change text.

## Product lesson learned

The tests you just copied don't use any AI. The seven that run a real agent do, and each one uses about 35,000 to 70,000 tokens (tokens are how an AI is billed).

The agent that built those seven recommended running them every week. I decided to run them only when an agent's instructions change, and only for that agent.

There's a catch, and I knew it when I picked. If the AI model behind an agent changes, the instructions are still the same, so nothing runs. For now I'm fine with that, and I can ask for a run when I switch models.

## Technical lesson learned

My test suite skipped any pull request that only changed text. That made sense until the text started giving orders, and I never changed that setting. Even with the new tests, you could have deleted every rule the guard has, and nothing would have failed.

Now the tests run in a check that doesn't skip text. If the guide gets a helper the guard hasn't heard about, it fails.

So far I've tested things I can change. Spot2Fish also has an AI fishing guide called Skipper, and its answers come from Azure, Microsoft's cloud. When Azure is slow, I can't do anything about it. Part 4 is about what happens to everybody else in the app while Skipper waits.

The tests in this post won't keep an AI agent's instructions from being wrong, but now a missing rule or a second copy that disagrees gets noticed. If you try one thing from this post, delete a rule from yours and see if anything tells you.
