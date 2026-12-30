---
slug: tdd-everything-heroku-load-testing
title: "TDD Everything Part 2: Load Testing My Heroku App for 5,000 Users I Don't Have Yet"
date: 2026-12-31
summary: My fishing app felt fast, but only a handful of people use it. So I filled a copy with 5,000 made-up anglers and gave it the traffic of a busy evening. Some pages took more than three seconds. When I went looking for the reason, I found a page that loaded 5,000 spots just to show 20. Here's how I fixed it, with a short script you can run on your own app.
cover: /blog/tdd-everything-heroku-load-testing/01-discover.jpg
cover_alt: Diagram of the Discover page, which loaded about 5,000 spots to show 20 before the fix and loads only the 20 after it
position: 7
tags: [tdd, testing, load-testing, heroku]
published: true
---

Spot2Fish has a page called Discover that shows you the newest fishing spots people have shared, 20 at a time. It had been fast every time I opened it. Then, the Saturday after Christmas, I filled a copy of the app with 5,000 made-up anglers and 10,000 spots, half of them public, and gave it the traffic of a busy evening. Some pages took more than three seconds, and the app needed more memory than the server I rent for it has.

It would've been easy to blame the server. But every time somebody opened Discover, the app loaded every public spot in the database, sorted them all, kept 20 and threw the rest away. It had been doing that all along. I just didn't have enough spots for anyone to feel it.

## Problem

In [Part 1](/blog/tdd-everything-code-agents-blog-post) I wanted to know if my tests would notice a mistake. This was a mistake they couldn't notice. The tests for Discover create a few spots, open the page and check that the right ones show up, and they did. None of them ever tried it with 10,000.

What bothers me about this kind of bug is when it shows up. The page gets a little slower with every spot somebody adds, so it's fine while the app is small and at its worst on the first evening a lot of people come by. I'd like Spot2Fish to have 5,000 active anglers one day. Right now it has a handful, on a [Basic dyno](https://devcenter.heroku.com/articles/dyno-sizes), which is a small server from Heroku that costs $7 a month. I had no idea how far apart those two things were, or what I'd do if the server ran out of room.

## Solution

I went at it the way I would any other test, by writing down what should be true before finding out what was.

"Fast enough" had to become a number first. If 4 in 100 of those 5,000 anglers are online on a busy evening, that's 200 people. If each of them opens a new page every 20 seconds, the app has to serve 10 pages a second. I decided that 95 out of 100 pages should come back within half a second, and that none of them should fail. I left the average out on purpose. If 90 pages are instant and 10 take five seconds, the average looks okay, and one in ten people is still sitting there waiting.

Then an agent wrote the script that checks it. It fills an empty database with made-up anglers, spots and catches, starts the app the same way Heroku does, and opens pages at that speed for 40 seconds. It only runs against a copy on a test machine, and there's no way to point it at the live site.

The goal was 95 out of 100 pages within half a second, and on the first run it took 3.4 seconds. In TDD you want to see the test fail first, so I suppose that was a good start.

### Follow the slowest page

Two pages stood out, Discover and the list of anglers, and both were loading far more than they showed. The anglers needed a different fix, which I'll get to further down. This is Discover, simplified a little:

```
# before
Spot.public_spots.to_a
  .sort_by(&:created_at)
  .reverse.first(20)

# after
Spot.public_spots
  .order(created_at: :desc)
  .limit(20)
```

They look alike and give you the same 20 spots. The difference is who does the work. In the first one, `to_a` tells the database to hand over everything, and Ruby builds an object for each of about 5,000 spots before it gets to the sorting. In the second one the database does the sorting, which it's very good at, and hands over 20. It can only do that quickly if there's an index on the column you sort by, so check that too. Spot2Fish has one on `created_at`.

![Discover before and after: it loaded about 5,000 spots to show 20, now it loads the 20. With both pages fixed, 95 of 100 pages on the same busy evening went from 3.4 seconds to 0.13](/blog/tdd-everything-heroku-load-testing/01-discover.jpg)

That fix wasn't the first thing to go in, though. Before it came a small test for the mistake itself, so I'd find out right away if it ever came back. I didn't want it to measure time, because that changes from one machine to the next, so it counts records instead. Rails announces every batch it builds, and a test can listen in while the page loads and add them up:

```ruby
RSpec.describe 'Discover',
               type: :request do
  it 'builds only what it shows' do
    owner = create(:user)
    create_list(:spot, 45, :public,
                users: [owner])
    sign_in create(:user)

    built = 0
    count = lambda do |*, rows|
      if rows[:class_name] == 'Spot'
        built += rows[:record_count]
      end
    end
    event =
      'instantiation.active_record'
    ActiveSupport::Notifications
      .subscribed(count, event) do
        get '/discover'
      end

    expect(response)
      .to have_http_status(:ok)
    expect(built).to eq(20)
  end
end
```

With the old code this fails with 45, and it only needs 45 spots to do it. That's the part I like most. It took 10,000 spots to find the problem, and a tiny test that runs with all the others can keep it from coming back.

With both pages fixed, I ran the same evening again. This time 95 out of 100 pages came back within 0.13 seconds, on the same machine, and the app used less than half the memory.

### Try it on your own app

You can look for this in your app without building what I built. All you need is one page, and a way to open it over and over at a steady pace:

```ruby
require 'net/http'

URL = URI(ARGV.fetch(0))
SECONDS = ARGV.fetch(1, '20').to_i
RATE = 10 # pages a second

def loaded?
  Net::HTTP.get_response(URL)
           .is_a?(Net::HTTPSuccess)
rescue StandardError
  false
end

start = Time.now
total = RATE * SECONDS
visits = Array.new(total) do |i|
  Thread.new do
    due = start + (i.to_f / RATE)
    sleep([due - Time.now, 0].max)
    ok = loaded?
    [Time.now - due, ok]
  end
end.map(&:value)

times = visits.map(&:first).sort
p95 = times[(total * 0.95).ceil - 1]
ms = (p95 * 1000).round
passed = visits.count(&:last)

puts "95 of 100 pages came back " \
     "within #{ms} ms"
puts "#{total - passed} failed"
```

Save it as `load.rb`, start your app on your laptop and run `ruby load.rb http://localhost:3000/your-page`. Pick a page that shows a list and doesn't need a login, because being sent to the login page counts as a failure here.

Start with the few rows you have now, and run it twice, because the first visits after a start are often slow. The second result is the one to keep. If that one still takes seconds, your laptop can't keep up with 10 pages a second, so lower `RATE` until it can. Then fill the table with as many rows as you hope to have in a year (a loop in the console will do), and do the same. If the time barely moves, that page is fine. If it climbs, the page does more work with every row you add, and you've found that out before your users did. Look first for code that loads everything and then picks, like mine did, and after that for a missing index.

If you write a script like this yourself, there's one line that's easy to get wrong. The clock starts at `due`, the moment a visitor would have clicked, even if the app is still busy with the people before them. If the script waited for each page to finish before asking for the next, a slow app would get fewer visitors, and it'd look a lot better than it is.

### What about a second server?

I still wanted to know what I'd do when the server ran out of room, so I kept turning up the traffic to see where it would give in. On the test machine it held up with 400 people online, and with 500 some pages took more than five seconds. (The exact point moves around from one run to the next, so I don't read much into it.)

The usual answer to that is a second server, so I checked if I could add one. I keep a file that says how my Heroku setup should look, and a script that compares it with the real thing, `bin/heroku-check`. I asked it about two servers and it said no, for two reasons. My $7 plan only allows one, which I could have looked up. The other one would've surprised me on the day I needed it: together, the two could run out of database connections.

A database only lets so many things talk to it at once. Each of them takes up a connection, and [the plan you pay for](https://devcenter.heroku.com/articles/heroku-postgres-plans) sets how many there are. Mine allows 20. One copy of my app can use up to 11: three for web requests, three for background jobs and five that the job system keeps for itself. So two copies can use 22. On a quiet day that would've worked fine. On the busy evening I'd bought the second server for, with a few more taken by whatever else needs the database, pages could have started to fail.

You can check yours in a few minutes. Add up the web threads and job threads on one server, and whatever your job system uses on top of that. Multiply by the number of servers you want, and compare that with what your database plan allows.

## Product lesson learned

The list of anglers was the harder one, because fixing it meant deciding who gets seen. The app ranks people in its own code before it shows them, and it used to load everybody to do it. Now it only ranks the 500 who signed in most recently, and everyone else comes after them. Nobody sees a difference yet, because there aren't 500 anglers. Once there are, you won't be near the top if you haven't opened the app in months. I'm fine with that, but it's a change to what people will see, and it came out of what looked like a speed fix.

## Technical lesson learned

Paying more wouldn't have fixed this. The [next plan up](https://www.heroku.com/pricing/) is $25 a month and has the same amount of memory, and Discover would still have been loading every public spot to show 20. I'd look at what a page loads before I look at what the server costs.

The load test doesn't tell me everything. The machine it runs on isn't a Heroku server, so I know the app got a lot faster and I still don't know how many people that $7 can handle. To find out I'd have to put a copy of the app on Heroku and push it until it breaks. There are also two places I haven't fixed, searching for an angler by name and looking for spots near you. Both still load more than they show, and the load test doesn't open them yet.

If you want to know where your app stands, I'd do it in this order:

1. Write down how many people you'd like to have online at once, and how long a page may take. Do it before you measure anything, or you'll talk yourself into whatever you get.
2. Pick the page with the longest list and run the script above with a few rows, then with a lot of them.
3. If it got slower, look for the place where your code loads everything and then picks. If there isn't one, look for a missing index.
4. If it was loading too much, write the test that counts, watch it fail, and then fix the page.

The load test also went easy on the app in one way. Spot2Fish has an AI fishing guide called Skipper that gets its answers from Azure, and in my busy evening nobody asked it anything. In Part 3 a few people do, on a day when Azure is slow.
