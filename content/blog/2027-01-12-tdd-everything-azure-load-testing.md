---
slug: tdd-everything-azure-load-testing
title: "TDD Everything Part 4: I Built a Fake Azure to See What Breaks When It's Slow"
date: 2027-01-12
summary: In a test, six questions to my fishing app's AI kept everybody else from opening a page for 40 seconds. The AI runs on Azure, Microsoft's cloud, and for the test I'd swapped in a fake Azure that's slow on purpose. The app already had a 20 second timeout, but a timeout only limits how long each question waits, not how many can wait at once. The fix, built with test-driven development (TDD), lets two questions wait and tells the rest to try again, so the other pages load right away. You can copy a small fake service from the post, to see if a slow service would lock up your app too.
cover: /blog/tdd-everything-azure-load-testing/01-before.jpg
cover_alt: Timeline of three web threads, all taken by questions to Azure for 40 seconds while every other page waits
position: 9
tags: [tdd, testing, load-testing, azure]
published: false
---

Six anglers asked Skipper a question. Somebody else only wanted to open the feed, and waited 39 seconds for it.

None of them were real. Skipper is the AI fishing guide in Spot2Fish, my fishing app, and its answers come from Azure, Microsoft's cloud. In [Part 2](/blog/tdd-everything-heroku-load-testing) I gave a copy of the app a busy evening's traffic, and nobody asked Skipper anything. This time six made-up anglers did, on an evening when Azure was slow.

The code already had a timeout to prevent this. The app stops waiting for Azure after 20 seconds, and [the comment above that number](https://github.com/scottmascio2115/spot2fish_v7/blob/main/lib/azure_service.rb) says it's there "so a slow Azure response can't pin a web worker." A web worker here is a thread, the part of the app that builds your page and sends it to you. The app has three of them, and all three were pinned, stuck waiting on Azure.

## Problem

When my own code is slow I can fix it. Azure isn't mine, and when it has a bad day I only control what my app does while it waits.

I had tests for Azure being down. A couple of them even pretended it had timed out, but they pretended right away, so nobody in the test had to wait. A slow Azure is harder to test, because I can't call Microsoft and ask for a bad evening, and every question to the real one costs money.

## Solution

So I built a fake one, or really, I had one of my AI agents build it. It's [a tiny server](https://github.com/scottmascio2115/spot2fish_v7/blob/main/script/load_test/azure_stand_in.rb) that answers the way Azure does, except I decide how long it takes. The app can't tell the difference.

Like in Part 2, I wrote down what should be true before running anything. The app has to serve 10 pages a second for 40 seconds, and about one in 20 of those is somebody saving a catch. Right at the start, six anglers ask Skipper one question each, all at once, and Azure takes 25 seconds to answer. For everybody else, 95 out of 100 pages should still come back within half a second, and none should fail.

Then I ran it. 95 out of 100 pages took up to 39 seconds, not half a second. Three of the saves failed, because my script gives up on a save 30 seconds after sending it.

### How 20 seconds turned into 39

Three threads work like a store with three registers open. Each one helps one person at a time, and everybody else stands in line.

A question for Skipper holds its register the whole time it's waiting on Azure. The first three questions took all three, and after 20 seconds the app gave up on them. Then the next three questions were at the front of the line, and they took all three for another 20. That's 40 seconds when nobody could open anything else. If you came by right after the questions did, you waited for nearly all of it.

![Before: six questions hold all three threads for 40 seconds, two rounds of 20, and every other page waits in line](/blog/tdd-everything-azure-load-testing/01-before.jpg)

So the timeout did its job six times, and the app was still stuck. A timeout limits how long each person waits. It doesn't limit how many can be waiting at once.

On Heroku, where the real app runs, it would look a little different. Heroku [gives up on a page after 30 seconds](https://devcenter.heroku.com/articles/request-timeout) and shows an error instead. In my test, 276 of the 400 pages took longer than that, counting the time they stood in line, because everybody already in line still had to be served after the questions were done. The line wouldn't move any faster, because the app doesn't know Heroku gave up. It still works on pages nobody is waiting for anymore.

### Keeping one thread free

The fix is to let only two questions wait on Azure at a time, so Skipper can never take the last thread. The third person to ask hears right away that Skipper is busy, and to try again in a moment. Being turned away doesn't use up one of their questions for the day.

This is called [a bulkhead](https://learn.microsoft.com/en-us/azure/architecture/patterns/bulkhead), after the walls inside a ship that keep one leak from filling the whole thing. (That page is from Microsoft, so Azure's own guide had the answer.)

This is still TDD (test-driven development), so the agent wrote failing tests first, and then [the fix](https://github.com/scottmascio2115/spot2fish_v7/blob/main/lib/skipper_slots.rb). Here's a smaller version:

```ruby
class Slots
  class Busy < StandardError; end

  def initialize(size)
    slots = Array.new(size, :slot)
    @free = Thread::Queue.new(slots)
  end

  def hold
    slot = take
    yield
  ensure
    @free << slot if slot
  end

  private

  def take
    # true: don't wait for one
    @free.pop(true)
  rescue ThreadError
    raise Busy
  end
end

RSpec.describe Slots do
  it 'turns the third caller away' do
    slots = Slots.new(2)

    slots.hold do
      slots.hold do
        expect { slots.hold {} }
          .to raise_error(Slots::Busy)
      end
    end
  end

  it 'frees a slot after an error' do
    slots = Slots.new(1)

    expect do
      slots.hold { raise 'down' }
    end.to raise_error('down')
    expect(slots.hold { :azure })
      .to eq(:azure)
  end
end
```

The line under `ensure` gives the slot back whether the call worked or not. It's easy to give it back only after a good answer. Then two failed questions would use up both slots, and Skipper would be busy until somebody restarted the app. Delete the line and the second test catches it.

To use it, put your own call in place of `ask_azure`:

```
AZURE = Slots.new(2)

begin
  answer = AZURE.hold do
    ask_azure(question)
  end
rescue Slots::Busy
  answer =
    'Busy, try again in a moment.'
end
```

I ran the same evening again, with Azure as slow as before. 95 out of 100 pages came back within 0.13 seconds, and none failed. Two of the questions still waited 20 seconds for nothing, but nobody else had to wait with them.

![After: two questions wait on Azure, four are told to try again, and the third thread keeps sending pages. 95 of 100 pages went from 39 seconds to 0.13](/blog/tdd-everything-azure-load-testing/02-after.jpg)

The limit also covers a gap in the timeout. The 20 seconds start over every time a piece of the answer arrives, so an answer that trickles in could hold a thread a lot longer. In a quick test with a one second timeout, an answer that came in five pieces took 3.5 seconds. Now that can only happen to two threads.

### Try it on your own app

Here's a slow service in Ruby, for step 4 below:

```ruby
require 'socket'

port = ARGV.fetch(0, '4000').to_i
seconds = ARGV.fetch(1, '25').to_i

REPLY = [
  'HTTP/1.1 200 OK',
  'Content-Length: 2',
  'Connection: close',
  '',
  '{}'
].join("\r\n")

host = '127.0.0.1'
server = TCPServer.new(host, port)
loop do
  client = server.accept
  Thread.new(client) do |socket|
    socket.readpartial(100_000)
    sleep seconds
    socket.write REPLY
    socket.close
  end
end
```

1. List the services your app calls while somebody is waiting for a page, like payments, email, maps or an AI.
2. Find the timeout for each one. If you never set it, look it up. Ruby's `Net::HTTP` [waits 60 seconds to connect and another 60 for an answer](https://docs.ruby-lang.org/en/3.4/Net/HTTP.html).
3. Work out your worst case. Divide the people who might ask at once by your web threads, round up, and multiply by the timeout. Mine was 6 divided by 3, times 20 seconds, so 40.
4. Save the slow service above as `slow.rb`, run `ruby slow.rb 4000 25`, and point a copy of your app at `http://localhost:4000` instead of the real one. If your app reads the answer, put a real one in place of `{}` and change `Content-Length` to its size in bytes.
5. Copy [the `load.rb` script from Part 2](/blog/tdd-everything-heroku-load-testing#try-it-on-your-own-app), which opens a page 10 times a second. Run `ruby load.rb http://localhost:3000/your-page` with a page that calls the service and doesn't need a login. While it runs, open a page that has nothing to do with the service. If that one hangs too, you have my problem.
6. Write the tests and add the limit. Restart your app before you run step 5 again, because it's still working through the pages from last time. The limit should be one less than the threads in one process (one running copy of the app), because each process keeps its own count.

If you call two slow services, give each its own limit, so a slow AI can't use up the slots your payments need. Together the limits still have to leave one thread free.

## Product lesson learned

The fix has a cost, and it's the anglers asking Skipper who pay it. Four of the six were turned away. Even on a good day, the third person to ask at the same moment hears that Skipper is busy.

I could have made the timeout shorter, but enough people asking at once would still take every thread. I'd rather have a few people try again than stop the app for everybody. If it happens a lot, the questions should move to a background job, which runs outside those three threads.

## Technical lesson learned

I'd tested Azure being down. Down turned out to be the easy one, because you get an error quickly and can handle it. When a service is slow, the error comes 20 seconds later, and by then there's a line out the door.

My own app has another service that could do this. The photos people upload are on Azure too, and nobody ever set a timeout for those, so on a bad day the app could wait a minute or more. That isn't part of the limit yet.

I also haven't run any of this on a real Heroku server, so I don't know yet how many people that one free thread can keep up with.

That's the last part of the series. Six questions don't keep anybody from opening the feed anymore. If you only try one thing, look up one timeout and do the math in step 3. All it takes is a pencil, and it tells you if the rest is worth your time.
