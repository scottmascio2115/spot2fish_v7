---
slug: tdd-everything-azure-load-testing
title: "TDD Everything Part 3: I Built a Fake Azure to See What Breaks When It's Slow"
date: 2027-01-12
summary: In my load test, six anglers asking the AI guide a question while Azure was slow left other people waiting 39 seconds for a page. I can't make the real Azure slow, so I built a stand-in that is.
cover: /blog/tdd-everything-azure-load-testing/01-three-threads.jpg
cover_alt: Diagram of three web threads all waiting on Azure, then with one kept free for everyone else
position: 8
tags: [tdd, testing, load-testing, azure]
published: false
---

By the end of [Part 2](/blog/tdd-everything-heroku-load-testing) the app could get through a busy evening on my test machine, as long as nobody talked to Skipper. That's the AI fishing guide in Spot2Fish, and its answers come from Azure. So for the last part I had six made-up anglers ask it a question while Azure was slow.

## Problem

If my code is slow I can fix it, and if the server is too small I can pay for more of it. Azure belongs to somebody else. When it has a bad day, the only thing I control is what my app does while it waits.

It's also hard to test. Every question to the real Azure costs money, and a load test against it would mostly tell me how fast Microsoft's servers are. What I cared about was Azure being slow, and I can't ask it to do that for me.

## Solution

So I wrote a fake one. `script/load_test/azure_stand_in.rb` is a tiny server that answers the way Azure OpenAI does, except I decide how it behaves. The app doesn't know the difference, and running it costs nothing.

You don't need much for this. Here's a slow service in plain Ruby:

```ruby
require 'socket'

port = ARGV.fetch(0, '4000').to_i
seconds = ARGV.fetch(1, '25').to_i

server = TCPServer.new('127.0.0.1', port)
loop do
  Thread.new(server.accept) do |socket|
    socket.readpartial(100_000)
    sleep seconds
    socket.write "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"
    socket.close
  end
end
```

Run it, set your app's address for the other service to `http://localhost:4000`, and click around while a request is waiting. Replace the `{}` with a real answer from that service if your app reads it, and fix the `Content-Length` to match. For the other kinds of bad day, set the seconds to 0 and change `200 OK` to `429 Too Many Requests` or `500 Error`.

The goals went in first, like last time. It's the same busy evening from Part 2, 10 pages a second, but six anglers each ask Skipper one question and Azure takes 25 seconds to answer. Everybody who isn't talking to Skipper should still get their page within 500 ms.

They didn't. The slowest 5 in 100 pages took 39 seconds or more, and three never loaded. Those are people opening the feed or a spot, nowhere near the AI. On Heroku it would look different but no better, because its router gives up after 30 seconds and shows an error page.

The app runs 3 threads, so it can work on 3 requests at once. Asking Skipper a question held one of them until Azure answered or 20 seconds went by, whichever came first. After three questions there were no threads left to serve a page, and the line kept growing.

I wrote the failing specs and then the fix, which is a short file called `lib/skipper_slots.rb`. Only two questions can be waiting on Azure at a time, so Skipper can't take the last thread. If you ask while both are taken, Skipper tells you right away that it's busy with another angler and to try again in a moment. That one doesn't count against your questions for the day.

This is called a bulkhead, after the walls inside a ship that keep one leak from flooding the whole thing. Here's a small one, with its test:

```ruby
class Slots
  class Busy < StandardError; end

  def initialize(size)
    @free = Thread::Queue.new(Array.new(size, :slot))
  end

  def hold
    slot = take
    yield
  ensure
    @free << slot if slot
  end

  private

  def take
    @free.pop(true) # true means don't wait for one
  rescue ThreadError
    raise Busy
  end
end

RSpec.describe Slots do
  it 'turns the third caller away while two are waiting' do
    slots = Slots.new(2)
    slots.hold do
      slots.hold { expect { slots.hold { :azure } }.to raise_error(Slots::Busy) }
    end
    expect(slots.hold { :azure }).to eq(:azure)
  end

  it 'gives the slot back when the call fails' do
    slots = Slots.new(1)
    expect { slots.hold { raise 'Azure is down' } }.to raise_error('Azure is down')
    expect(slots.hold { :azure }).to eq(:azure)
  end
end
```

The `ensure` is what gives the slot back when a call fails. To see that, replace everything from `yield` down to `@free << slot if slot` with `yield.tap { @free << slot }`, which only gives it back after a call that worked. The second test goes red. Without it, two failed calls would use up both slots and nobody could ask Skipper anything until the app restarted.

And this is where the call goes, with your own code in place of `ask_azure`:

```
AZURE = Slots.new(2)

begin
  answer = AZURE.hold { ask_azure(question) }
rescue Slots::Busy
  answer = 'Busy right now, please try again in a moment.'
end
```

Make it one smaller than the web threads in one process, since each process gets its own `AZURE`. If you call two slow services, count them together, or between them they can still take every thread. I haven't done that yet. My trip pages ask a weather service for the forecast, and that isn't counted. It gives up after a few seconds, so I started with Azure.

I could've lowered the 20 second timeout instead. That helps, but a long answer from an AI can take a while on a normal day, and three people asking at once would still have stopped the site for as long as the timeout is.

I ran the same test again. This time 95 of 100 pages came back within 132 ms, and none failed. The two questions that got through still timed out after 20 seconds, because Azure was still slow, and those anglers saw a message asking them to try again. The difference is that nobody else had to wait with them. One free thread was enough for everyone else at 10 pages a second. At some higher number it won't be, and then I'd need more threads or a second dyno.

![Three threads before and after the fix](/blog/tdd-everything-azure-load-testing/01-three-threads.jpg)

Then I tried the other kind of bad day. Azure limits how much you can use per minute, and past that it answers with a 429, which means too many requests. I set the fake one to refuse everything. Every angler got a message saying Skipper hit a snag and to try again, and the pages stayed fast. It passed the first time.

So, like the Heroku check, I hadn't seen it go red. I broke the code that handles the error and ran it again, and all six anglers got an error page instead of the message. The test caught it, and I put the code back.

Photos are the other thing I keep on Azure. For those I didn't have to write a fake, because Microsoft makes one called Azurite that you can run yourself.

## Product lesson learned

The fix has a cost. Four of the six anglers were turned away without waiting. Even on a good day, the third person to ask at the same moment gets turned away.

I'm fine with that for now. Being told to try again in a moment is a little annoying, but it's a lot better than the whole app stopping. If I see it happen a lot, the questions should move to a background job so they don't hold a thread at all. They also hold a database connection while they wait, and Part 2 was about how few of those I have.

## Technical lesson learned

I'd tested Azure being down before, and I hadn't tested it being slow. When a service is down you usually get an error quickly and you can handle it. When it's slow, your app sits there waiting, and it can run out of threads without a single error.

For every service your app calls, these are worth answering:

1. What's the timeout? If you never set one, look up the default. Ruby's `Net::HTTP` waits 60 seconds to connect and another 60 for an answer.
2. How many web threads do you have, and how many of them can be stuck waiting on that service at once?
3. What does the person see when there's no answer?
4. Does a test cover slow, down and refused?

That's the last of the three parts. If you only try one thing from them, I'd make it the slow service, because it's a few lines of code and it found the worst problem I had.

What I still haven't done is run any of this against a real dyno. That needs a second copy of the app on Heroku, and it's the next test I'd like to see fail.
