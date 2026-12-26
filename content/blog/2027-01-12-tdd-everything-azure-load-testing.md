---
slug: tdd-everything-azure-load-testing
title: "TDD Everything Part 3: Azure Environment and Load Testing"
date: 2027-01-12
summary: In my load test, six anglers asking the AI guide a question while Azure was slow left other people waiting 39 seconds for a page. I can't make the real Azure slow, so I built a stand-in that is.
cover: /blog/tdd-everything-azure-load-testing/01-three-threads.jpg
cover_alt: Diagram of three web threads all waiting on Azure, then with one kept free for everyone else
position: 8
published: false
---

By the end of [Part 2](/blog/tdd-everything-heroku-load-testing) the app could get through a busy evening on my test machine, as long as nobody talked to Skipper. That's the AI fishing guide in Spot2Fish, and its answers come from Azure. So for the last part I had six made-up anglers ask it a question while Azure was slow.

## Problem

If my code is slow I can fix it, and if one dyno isn't enough I can pay for two. Azure belongs to somebody else. When it has a bad day, the only thing I control is what my app does while it waits.

It's also hard to test. Every question to the real Azure costs money, and a load test against it would mostly tell me how fast Microsoft's servers are. What I cared about was Azure being slow, and I can't ask it to do that for me.

## Solution

So I wrote a fake one. `script/load_test/azure_stand_in.rb` is a tiny server that answers the way Azure OpenAI does, except I decide how it behaves. The app doesn't know the difference, and running it costs nothing.

The goals went in first, like last time. It's the same busy evening from Part 2, 10 pages a second, but six anglers each ask Skipper one question and Azure takes 25 seconds to answer. Everybody who isn't talking to Skipper should still get their page within 500 ms.

They didn't. The slowest 5 in 100 pages took 39 seconds or more, and three never loaded. Those are people opening the feed or a spot, nowhere near the AI.

The app runs 3 threads, so it can work on 3 requests at once. Asking Skipper a question held one of them until Azure answered or 20 seconds went by, whichever came first. After three questions there were no threads left to serve a page, and the line kept growing.

I wrote the failing specs and then the fix, which is a short file called `lib/skipper_slots.rb`. Only two questions can be waiting on Azure at a time, so there's always a thread for everyone else. If you ask while both are taken, Skipper tells you right away that it's busy with another angler and to try again in a moment. That one doesn't count against your questions for the day.

I ran the same test again. This time 95 of 100 pages came back within 132 ms, and none failed. The two questions that got through still timed out after 20 seconds, because Azure was still slow, and those anglers saw a message asking them to try again. The difference is that nobody else had to wait with them.

![Three threads before and after the fix](/blog/tdd-everything-azure-load-testing/01-three-threads.jpg)

Then I tried the other kind of bad day. Azure limits how much you can use per minute, and past that it answers with a 429, which means too many requests. I set the fake one to refuse everything. Every angler got a message saying Skipper hit a snag and to try again, and the pages stayed fast. It passed the first time.

So, like the Heroku check, I hadn't seen it go red. I broke the code that handles the error and ran it again, and all six anglers got an error page instead of the message. The test caught it, and I put the code back.

Photos are the other thing I keep on Azure, in Blob Storage. The tests for those run against Azurite, Microsoft's own copy of Blob Storage that you can run yourself. One of them tries to release the app with the wrong key and expects the release to be stopped. Real releases get checked too: `bin/rails storage:verify` uploads a file to the real storage and reads it back before the new version goes live.

## Product lesson learned

The fix has a cost. Four of the six anglers were turned away without waiting. Even on a good day, the third person to ask at the same moment gets turned away.

I'm fine with that for now. Being told to try again in a moment is a little annoying, but it's a lot better than the whole app stopping. If I see it happen a lot, the questions should move to a background job so they don't hold a thread at all.

## Technical lesson learned

I'd tested Azure being down before, and I hadn't tested it being slow. When a service is down you usually get an error quickly and you can handle it. When it's slow, your app sits there waiting, and it can run out of threads without a single error.

That's all three parts. The steps were the same for a rate limit, a prompt, a blog post, a Heroku plan and somebody else's cloud. I write down what has to be true, watch it fail and fix it. If it passes the first time, I go looking for a way to make it fail.

Two things are still open. I haven't seen any of this on a real dyno with real load, and `bin/heroku-check --dynos 2` is still red. That one stays red until there are enough anglers to need a second dyno.
