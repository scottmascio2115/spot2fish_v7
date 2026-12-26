---
slug: tdd-everything-heroku-load-testing
title: "TDD Everything Part 2: Heroku Environment and Load Testing"
date: 2027-01-05
summary: I wrote down what my Heroku setup has to look like and how fast the app has to be with 200 anglers online, then ran both as tests. The load test failed by a lot, and a bigger server wouldn't have fixed it.
cover: /blog/tdd-everything-heroku-load-testing/01-before-after.jpg
cover_alt: Chart of page times before and after the fix, against the 500 ms goal
position: 7
published: false
---

[Part 1](/blog/tdd-everything-code-agents-blog-post) was about writing the test first for things in my repo: the code, the settings, the agents, even the post. The server was the first thing that isn't, so I tried the same steps on Heroku.

## Problem

I want Spot2Fish to have 5,000 active anglers and 10,000 spots. Right now it runs on one Basic dyno, which is Heroku's $7 a month server with half a gigabyte of memory. I couldn't have told you if that was enough. It's fine for the handful of people using it today, and that's all I knew.

I needed to know if Heroku was set up the way I thought it was, and if the app would hold up when a lot of people open it at once.

## Solution

The setup is a lot like testing environment variables. `config/heroku.yml` says what production has to look like: how many dynos, the command they run, which settings have to be there, how many database connections the plan allows. `bin/heroku-check` asks Heroku's API and compares the two. It only reads, so it can't change anything.

It passed the first time, so I still hadn't seen it fail. I asked it something I expected to go red: could I run two dynos? `bin/heroku-check --dynos 2` failed for two reasons. The Basic plan only allows one. And two dynos need 25 database connections, counting a few kept spare, on a database plan that stops at 20. I'd have found that out on the day I needed the second dyno.

For the load I wrote the goals down before running anything, in `script/load_test/goals.yml`. Say 4 in 100 of those 5,000 anglers are online at the same time. That's 200 people on a busy evening. If each one opens a page every 20 seconds, that's 10 pages a second. I want 95 of every 100 pages back within 500 ms, no failed pages, and no more than 512 MB of memory, because that's all the dyno has.

`script/load_test.rb` fills an empty database with 5,000 anglers, 10,000 spots, 25,000 catches and 10,000 posts. Then it starts the app with the same command Heroku uses and opens pages at that rate for 40 seconds. It never touches the live site, and I left out any option to point it there.

It failed by a lot. The slowest 5 in 100 pages took 3.4 seconds or more, and the app used 561 MB, which is more than the dyno has.

Two pages were doing it. Discover shows you 20 things at a time, and to pick them it loaded every public spot in the database, about 5,000 of them, along with every angler. The Anglers page did the same with the anglers. In a small database that takes no time at all, so nobody noticed.

The failing specs went in first. They count what those two pages load, and they stayed red until the pages only loaded what they show. In the same load test, 95 of 100 pages now come back within 127 ms, and the app uses 251 MB.

![Page times before and after, against the 500 ms goal](/blog/tdd-everything-heroku-load-testing/01-before-after.jpg)

Once it passed, I kept turning it up to see where it breaks. At 20 pages a second, which would be about 400 anglers online, it only just makes the goal. At 25 it can't keep up, and the slow pages take 5 seconds.

![How the app does as the pages per second go up](/blog/tdd-everything-heroku-load-testing/02-capacity.jpg)

## Product lesson learned

The easy answer to a slow app is a bigger server. The next one up, Standard-1X, is $25 a month and has the same half a gigabyte. I'd have been paying more, and Discover would still have been loading every spot in the database.

I do know what to buy now, though. When one dyno isn't enough, I need a different dyno plan and a bigger database plan at the same time, and the two-dyno check stays red until I have both.

## Technical lesson learned

I'm glad I wrote the goal down before I ran the test. Once you've seen 3.4 seconds, it's tempting to decide that 4 would be fine.

There's a gap in this one. The load test runs on a machine with 4 cores, and that isn't a dyno. It's good for comparing before and after, and it'll catch the next page that loads the whole database. It can't tell me what my dyno would do with 400 people. For that I'd need a second copy of the app on Heroku to test against, and I haven't paid for one yet.

It runs every night now, and on any pull request that touches those pages.

The test also went easy on the app in one place. Spot2Fish has an AI fishing guide called Skipper that runs on Azure, and in this test nobody asked it anything. Part 3 is what happened when they did.
