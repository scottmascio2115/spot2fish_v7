---
slug: tdd-everything-heroku-load-testing
title: "TDD Everything Part 2: Load Testing My Heroku App for 5,000 Users I Don't Have Yet"
date: 2026-12-31
summary: A slow app doesn't always need a bigger server. I filled a copy of my fishing app with 5,000 made-up anglers and gave it the traffic of a busy evening, and some pages took more than three seconds. One page was loading 5,000 spots just to show 20. Once I had that page and one more like it loading far less, 95 out of 100 pages came back within 0.13 seconds on the same machine. The post has a short script that helps you find pages like these in your own app, and a small test, written with test-driven development (TDD), that keeps the problem from coming back.
cover: /blog/tdd-everything-heroku-load-testing/01-discover.jpg
cover_alt: Diagram of the Discover page, which loaded about 5,000 spots to show 20 before the fix and loads only the 20 after it
position: 7
tags: [tdd, testing, load-testing, heroku]
published: true
---

Before you pay for a bigger server, look at what your pages load. One of mine was loading a lot more than it showed.

Spot2Fish, my fishing app, has a page called Discover that shows you the newest fishing spots people have shared, 20 at a time. It had been fast every time I opened it.

Then I filled a copy of the app with 5,000 made-up anglers and 10,000 spots, half of them public, and gave it the traffic of a busy evening. Some pages took more than three seconds, and the app needed more memory than the server I rent for it has.

It would've been easy to blame the server. But every time somebody opened Discover, the app loaded every public spot in the database, sorted them all, kept 20 and threw the rest away. It had been doing that all along. I just didn't have enough spots for anyone to feel it.

## Problem

My tests couldn't have told me. In [Part 1](/blog/tdd-everything-code-agents-blog-post) I wanted to know if they'd notice a mistake, and this was one they had no way to see.

The tests for Discover create a few spots, open the page and check that the right ones show up, and they did. None of them ever tried it with 10,000.

I'd like Spot2Fish to have 5,000 active anglers one day. Right now it has a handful, on a [Basic dyno](https://devcenter.heroku.com/articles/dyno-sizes), which is a small server from Heroku that costs $7 a month. I had no idea if that server could handle 5,000 of them.

You could say an app with a handful of users doesn't need to worry about this yet, and on most days you'd be right. What bothers me is when this kind of bug shows up. The page gets a little slower with every spot somebody adds, so it's at its worst on the first evening a lot of people come by.

## Solution

The way to find out is a load test: you send a copy of your app the traffic you're hoping for, and see if it holds up. I went at it the way I would any other test, by writing down what should be true before finding out what was.

"Fast enough" had to become a number first. If 4 in 100 of those 5,000 anglers are online on a busy evening, that's 200 people. If each of them opens a new page every 20 seconds, the app has to serve 10 pages a second. I decided that 95 out of 100 should come back within half a second, and that none should fail.

I left the average out on purpose. If 90 pages are instant and 10 take five seconds, the average looks okay, and one in ten people is still sitting there waiting.

Then one of my AI agents wrote [the script that checks it](https://github.com/scottmascio2115/spot2fish_v7/blob/main/script/load_test.rb). It fills an empty database with made-up data, starts the app the same way Heroku does, and opens pages at that speed for 40 seconds. It only runs against a copy on a test machine, and there's no way to point it at the live site.

On the first run, 95 out of 100 pages came back within 3.4 seconds, when the goal was half a second. In TDD, which is short for test-driven development, you want to see the test fail first, so I suppose that was a good start.

### The page that loaded everything

The agent looked into why the slow pages were slow, and two stood out, Discover and the list of anglers. Both were loading far more than they showed.

The list of anglers needed a different fix, and I'll come back to it near the end. This is Discover, simplified a little (the app is written in Ruby on Rails):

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

They look alike and give you the same 20 spots. The difference is who does the work. The first one is like having every book in the library carried to your desk so you can find the 20 newest, and the second one is like asking the librarian for them.

In the first one, `to_a` tells the database to hand over everything, and Ruby builds an object for each of about 5,000 spots before it gets to the sorting. In the second one the database does the sorting, which it's very good at, and hands over 20.

To stay quick as the table grows, the column you sort by needs an index, a sorted list the database keeps on the side. Spot2Fish has one on `created_at`.

### A small test that keeps it fixed

The load test needs 10,000 spots and a few minutes, so it isn't something you'd run after every change. That's why the agent wrote a small test for this one mistake before it wrote [the fix](https://github.com/scottmascio2115/spot2fish_v7/commit/3dbba80a9ee0a81a2c09a094f07cfc98d87536ac).

The test doesn't measure time, because that changes from one machine to the next. It counts records, the objects Rails builds from the rows in the database. [Rails announces how many it built each time](https://guides.rubyonrails.org/active_support_instrumentation.html), and a test can listen in while the page loads and add them up.

It's written in [RSpec](https://rspec.info), a testing tool for Ruby. `create` and `create_list` make the test records (that's [FactoryBot](https://github.com/thoughtbot/factory_bot)), and `sign_in` comes from [Devise](https://github.com/heartcombo/devise), which handles my logins:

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

With both pages fixed, I ran the same evening again. This time 95 out of 100 pages came back within 0.13 seconds, on the same machine. The app used less than half the memory, so it fits on the server I already rent.

![Discover before and after: it loaded about 5,000 spots to show 20, now it loads the 20. With both pages fixed, 95 of 100 pages on the same busy evening went from 3.4 seconds to 0.13](/blog/tdd-everything-heroku-load-testing/01-discover.jpg)

### Could I have added a second server?

If I had blamed the server, the usual answer would've been to add a second one, so I checked if I even could.

I keep [a file that says how my Heroku setup should look](https://github.com/scottmascio2115/spot2fish_v7/blob/main/config/heroku.yml), and a script that compares it with the real thing. The script said no to two servers. One reason is that my $7 plan only allows one, which I could have looked up.

The other I wouldn't have found until the day I needed it: two servers could run out of database connections. A database only lets so many things talk to it at once, and each one takes up a connection. [My plan](https://devcenter.heroku.com/articles/heroku-postgres-plans) allows 20.

Every server runs its own copy of the app, and one copy can use up to 11. Three are for the pages people open. Three are for background jobs, work like sending an email that happens after the page is done. The other five are for the program that hands out those jobs, which is more than the pages get.

![Database connections: one server can use 11 (3 for pages, 3 for background jobs, 5 for the program that hands out the jobs), two servers can use 22, and the plan allows 20](/blog/tdd-everything-heroku-load-testing/02-connections.jpg)

Two servers can use 22. On a quiet day that would've worked fine. On a busy evening, which is the only time I'd want a second server, pages could have started to fail.

To check yours, add up what one server can use, multiply it by the servers you want, and compare that with your plan.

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

If you write a script like this yourself, there's one line that's easy to get wrong. The clock starts at `due`, the moment a visitor would have clicked, even if the app is still busy with the people before them.

If the script waited for each page before asking for the next, a slow app would get fewer visitors, and it'd look a lot better than it is.

To try it, save the script as `load.rb` and then:

1. Write down how many people you'd like to have online at once, and how long a page may take. Do it before you measure, or you'll talk yourself into whatever you get.
2. Pick a page that shows a list and doesn't need a login. With the app running on your laptop, run `ruby load.rb http://localhost:3000/your-page` twice and keep the second result, because the first visits are often slow. If it still takes seconds, lower `RATE` until your laptop can keep up.
3. Fill the table with as many rows as you hope to have in a year (a loop in `rails console` will do), and run it again. If the time barely moves, that page is fine.
4. If it climbs, look for code that loads everything and then picks, like mine did. If there isn't any, look for a missing index.
5. Write the test that counts records, with your own page in it. Watch it fail, and then fix the page.

## Product lesson learned

The other slow page, the list of anglers, was harder to fix, because it meant deciding who gets seen.

The app ranks people before it shows them, and it used to load everybody to do it. The agent's fix ranks only the 500 who signed in most recently, and everyone else comes after them.

Nobody sees a difference yet, because there aren't 500 anglers. Once there are, you won't be near the top if you haven't opened the app in months. I'm fine with that, but it's a change to what people will see, and it came out of what looked like a speed fix.

## Technical lesson learned

Paying more wouldn't have fixed Discover. The [next plan up](https://www.heroku.com/pricing/) is $25 a month and has the same amount of memory, and the page would still have been loading every public spot to show 20.

The load test doesn't tell me everything. The machine it runs on isn't a Heroku server, so I still don't know how many people that $7 can handle. To find out I'd have to put a copy of the app on Heroku and push it until it breaks.

Searching for an angler by name and looking for spots near you also still load more than they show, and the load test doesn't open those yet.

Even with those gaps, the code has tests now, and a script checks how the server is set up. The instructions I give my AI agents still had no tests, and the agents are the ones writing the code. In Part 3 I test the instructions.

Until then, if your app feels slow, or you're afraid it will, don't start with the server. Pick one page that shows a list and count what it loads.
