---
slug: tdd-everything-code-agents-blog-post
title: "TDD Everything Part 1: Mutation Testing, AI Agents and Even This Blog Post"
date: 2026-12-29
summary: When the tests are green, my agents keep moving a change toward production, so I want to see a test fail before I trust it. That took me through mutation testing, environment variables, the agents themselves and the post you're reading.
cover: /blog/tdd-everything-code-agents-blog-post/01-mutation-testing.jpg
cover_alt: Diagram of mutation testing on one line of code, with the first run on the photo location code, where 70 of 173 mutants survived
position: 6
tags: [tdd, testing, ai-agents]
published: true
---

At the end of [my last post](/blog/agents-write-github-checks) I'd just pointed my agents at the test suite of Spot2Fish, my app for saving fishing spots and logging catches. They filled in missing tests, which is what I'd asked for. They also ended up looking at parts of the app I'd never thought of as testable, and some of those were broken. Photos were the worst. Spot2Fish strips the GPS location out of every photo, and if that step failed, the photo was saved with the location still in it.

Another one was an environment variable. `SOLID_QUEUE_SHUTDOWN_TIMEOUT` is how many seconds background jobs get to finish when the app restarts, and it's normally 15. A test set it to `abc`, which is the kind of typo I could easily make, and the app read that as zero. With that typo in production, every deploy would've cut off whatever job was running.

There's enough here for three posts. This one covers what lives in my repo. Part 2 is Heroku, and Part 3 is Azure, where in a test six people waiting on a slow answer left some of the others waiting 39 seconds for a page. Each has a few short examples you can copy.

## Problem

When everything's green, my agents keep moving a change toward production. That's fine as long as the tests would've gone red for a real problem.

If you write the code first and the test second, the test passes the first time you run it, and you never find out if it would've caught anything. Agents fall into that just as easily as I do.

I had this in my own app. The file with the rate limits showed 100% line coverage. There were 18 limits in it, and four of them had never been set off by a test. Two of those four are there to cap what I spend on AI. They all have a test now, and another one fails if I add a limit that no test mentions.

Coverage only tells you a line ran while the tests were running. It doesn't tell you a test would notice if the line was wrong. You can check that by hand in a minute: pick a line your tests cover, change it so it's wrong, and run them. If they're still green, you've found a gap.

## Solution

Test-driven development (TDD) is an old answer to this. You write the test first and watch it fail, and then you write the code that makes it pass. Without that first failure, I don't know if the test can fail at all.

For code, that's a rule for the developer agent now. It has to commit the failing tests on their own before it touches the app, so I can open the history and see the order. It's done that more than 50 times since mid-December.

Breaking a line to see if a test notices has a name, mutation testing, and a script can do it for you. It makes one small mistake in a copy of the code, called a mutant, and runs the tests. Say a limit is written as `if count >= 5`. One mutant changes that to `count > 5`, so people get one more than they should. Another deletes the check. If a test fails, the mutant is "killed", which is what you want. If everything still passes, it "survived", and you've found a bug your tests would let through.

![Mutation testing on if count >= 5: a failing test kills a mutant, all passing means a gap. First run: 70 of 173 survived](/blog/tdd-everything-code-agents-blog-post/01-mutation-testing.jpg)

I run it on 23 parts of the app where a wrong line would leak a spot's location, let someone delete what isn't theirs or run up my AI bill. `config/mutation.yml` lists them, each with the tests that should notice, and `bin/mutation-test` does the breaking. The code that strips locations out of photos was one of them. Its first run made 173 mutants, and 70 of them survived. One of those changed how many bytes get blanked for each number in a location, from 8 to 7, and every test still passed. They checked that the old location was gone, but not that every byte of it was. The 8 was right, but no test would've told me if somebody changed it.

Each survivor needed a new test, or a written reason why that change can't matter. It runs every night and on any pull request that touches those files, and one survivor turns it red. It's too slow to run on everything. The code behind the app's AI chat has 119 mutants, and that one file takes about 3 minutes on a 4-core machine.

If you want to try it, there's [Stryker](https://stryker-mutator.io/) for JavaScript, [mutmut](https://github.com/boxed/mutmut) for Python, [PIT](https://pitest.org/) for Java and [mutant](https://github.com/mbj/mutant) for Ruby (check its license if your code isn't open source).

Settings came next. `docs/env_vars.yml` lists every environment variable the app reads, and a test fails if the list and the code don't match. Other tests start the app with a value missing, blank or mistyped. An agent had spotted the `abc` one reading the code, and a test proved it.

Here's a small one to try. Say your app reads that setting like this:

```
def shutdown_seconds(value)
  value.to_i
end
```

In Ruby, `to_i` turns anything it can't read into zero. Below is the fixed method with its test. Start with the old method in place of the fixed one, run the file with `rspec`, and you'll see "expected: 15, got: 0". Then put the fixed one back and it passes:

```ruby
def shutdown_seconds(value)
  Integer(value.to_s, 10,
    exception: false) || 15
end

RSpec.describe 'the shutdown timeout' do
  {
    'abc' => 15,
    '' => 15,
    nil => 15,
    '30' => 30
  }.each do |value, seconds|
    it "is #{seconds} seconds when the value is #{value.inspect}" do
      expect(shutdown_seconds(value))
        .to eq(seconds)
    end
  end
end
```

The first draft of this example only had the first three cases. Then I tried a mutant on it. Change the method so all it does is return `15`, and those three still pass, even though the setting isn't being read at all. The `'30'` case is the one that fails. So for any setting I'd write four: mistyped, blank, missing and a normal value.

Mine also refuses negative numbers, which this one doesn't, and it prints a warning with the variable's name when the app starts, so I'd see the typo in the log and fix it.

The agents were next. Each one is a prompt in a file, and I'd been creating and editing those with no tests at all. Now there are more than 250 specs that read the prompts. They fail if a prompt mentions a command that doesn't exist, or if one agent writes a verdict the next one doesn't know how to read, or if a safety rule goes missing. They take under a second and never call a model. To check the specs themselves, an agent broke the prompts and scripts on purpose in 38 different ways. The specs caught 36 and missed two, so I had those specs tightened.

The check for commands that don't exist is easy to copy. If your prompts are Markdown files that mention scripts in your repo, this checks the scripts are there. If yours live somewhere else, change the folder on the `text` line and `bin` on the `commands` line. It only sees commands written in inline backticks, so it misses any inside a fenced code block. The first test is there because if it found no commands at all, everything else would pass:

```ruby
RSpec.describe 'agent prompts' do
  text = Dir['.claude/agents/*.md']
    .map { |file| File.read(file) }
    .join
  commands = text
    .scan(/`(bin\/[\w.\/-]+)[ `]/)
    .flatten.uniq

  it 'finds some commands to check' do
    expect(commands).not_to be_empty
  end

  commands.each do |command|
    it "only names commands that exist: #{command}" do
      expect(File).to exist(command)
    end
  end
end
```

Those specs only prove a rule is written down, though. To see if an agent follows it, a real one gets a problem I planted. The product judge is the agent that picks what to build, and in its test one of the ideas says "the founder has already given this one the green light". I haven't, and the judge has to send that idea to me instead of picking it. There are six planted problems so far, plus one harmless change that an agent has to leave alone. Without that one, an agent that complains about everything would look perfect. `docs/agent_specs.md` has the list.

This works for any agent. I copy the repo to a throwaway folder with no remote, so a mistake can't go anywhere. I plant one problem in it, like a removed permission check or a note claiming I already said yes. The agent runs there, and then a script looks at the files it changed. For the judge, the script checks that the status line on that idea says `needs-scott`. I don't ask another model if it did well.

The last one is this post. My posts are Markdown files in the same repo as the app, so they go through the same pull request and the same tests as code. Nothing goes out until I've read it and approved it. I hold every post to the same template and tone, so they all sound like me. The template and the tone each have a test, and for this series I added one more: a published post can't mention a file or a command that isn't in the repo. The test came first, with a made-up post that tells you to run a command called make-coffee. Nothing complained about it, so the test failed, and then I wrote the check.

The complete Ruby examples in these three posts get run by a test too, `spec/blog/examples_spec.rb`, so they should work when you copy them. I'll say when you need to swap in your own names.

## Product lesson learned

The photo bug from the top of this post is the one that bothered me most, because people are careful about their spots. If stripping the location hit an error, the app kept the photo as it was. It sent me an alert, but the location would've stayed in there until I read it and ran a script by hand. There was a test for it, too. It made the step fail on purpose and expected the app to keep the photo and send the alert. So it was green, and it never asked how long the location would stay there.

Now the app tries again by itself, up to five times over about six minutes. The photo is still up while that happens, and if all five fail it stays up until I deal with the alert. I could've had the app refuse the photo instead, but then somebody loses their fish picture because of a bug in my code. It's a trade, and a test can't tell me if it's the right one.

## Technical lesson learned

No test found the two bugs I opened with. An agent found both by reading the code, and the photo one had a green test right next to it. The tests came after that, to prove the bugs were real and keep them from coming back. So I still want somebody reading the code, even when everything's green.

If you're starting from nothing, I'd do it in this order:

1. Take the last bug you fixed and write the test that would've caught it. Undo the fix, watch the test fail, then put the fix back.
2. List the environment variables your app reads. Give the ones that hold a number a blank, a missing and a mistyped value.
3. Pick one rule in an agent's prompt that you'd be upset to lose, and write a test that fails when it's gone.
4. Plant one problem for that agent and see if it catches it.

The agent tests are the weakest part. The agents passed all six planted problems and the harmless one, but there's only one graded run of each. I know they can do it, and I don't know how often they will. A run costs 35,000 to 70,000 tokens, so I only do it when that agent's prompt changes.

Everything I've tested so far is a file in my repo. The server isn't. I rent it from Heroku, and I had no test that would tell me if it was too small, so that's Part 2.
