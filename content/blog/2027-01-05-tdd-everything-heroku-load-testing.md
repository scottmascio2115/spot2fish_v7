---
slug: tdd-everything-heroku-load-testing
title: "TDD Everything Part 2: Load Testing My Heroku App for 5,000 Users I Don't Have Yet"
date: 2027-01-05
summary: I wrote down what my Heroku setup has to look like and how fast the app has to be, then checked the setup on Heroku and the speed on a test copy with 5,000 anglers in it. The speed test failed by a lot, and two pages that loaded far too much were the reason.
cover: /blog/tdd-everything-heroku-load-testing/01-before-after.jpg
cover_alt: Chart of page times before and after the fix, against the 500 ms goal
position: 7
tags: [tdd, testing, load-testing, heroku]
published: false
---

[Part 1](/blog/tdd-everything-code-agents-blog-post) was about writing the test first for things in my repo: the code, the settings and the agents. The posts go through tests, too. Nothing goes out until I've read it and approved it. I hold every post to the same template and tone, so they all are consistent.

I wanted that for my server, too: write down what it should be, then check it. It's the first thing in this series that isn't a file in my repo, so I tried it on Heroku. Two things came out of it. If I add a second server, the two of them could run out of database connections. And with 5,000 anglers in the database, some pages took 3.4 seconds.

## Problem

I want Spot2Fish to have 5,000 active anglers and 10,000 spots. Right now it runs on one [Basic dyno](https://devcenter.heroku.com/articles/dyno-sizes), which is Heroku's $7 a month server with half a gigabyte of memory. I couldn't have told you if that was enough. It's fine for the handful of people using it today, and that's all I knew.

I needed to know if Heroku was set up the way I thought it was, and if the app would hold up when a lot of people open it at once.

## Solution

The setup is a lot like testing environment variables. `config/heroku.yml` says what production has to look like: how many dynos, the command they run, which settings have to be there, how many database connections the plan allows. `bin/heroku-check` asks Heroku's API and compares the two. It only reads, so it can't change anything.

It passed the first time, so I still hadn't seen it fail. I asked it something I expected to go red: could I run two dynos? `bin/heroku-check --dynos 2` failed for two reasons. The Basic plan only allows one. And two busy dynos can need 25 database connections, counting a few kept spare, on a [database plan](https://devcenter.heroku.com/articles/heroku-postgres-plans) that stops at 20. I'd have found that out on the day I needed the second dyno.

You can do that math for your own app without any script. Every web thread can hold a database connection, and so can every background job thread. My app can open 11 on each dyno: 3 for web threads, 3 for background job threads and 5 the job queue uses to run itself. Two dynos is 22, plus 3 I keep free for migrations and a console, and that's 25. `heroku pg:info` shows how many your plan allows.

For the load I wrote the goals down before running anything, in `script/load_test/goals.yml`. Say 4 in 100 of those 5,000 anglers are online at the same time. That's 200 people on a busy evening. If each one opens a page every 20 seconds, that's 10 pages a second. I want 95 of every 100 pages back within 500 ms, no failed pages, and no more than 512 MB of memory, because that's all the dyno has.

The "95 of every 100" part is called the 95th percentile, or p95. An average hides the bad ones. If 90 pages take 50 ms and 10 take 5 seconds, the average is about half a second, which looks okay, and one page in ten still took 5 seconds.

`script/load_test.rb` fills an empty database with 5,000 anglers, 10,000 spots, 25,000 catches and 10,000 posts. Then it starts the app with the same command Heroku uses and opens pages at that rate for 40 seconds. It never touches the live site, and I left out any option to point it there.

It also doesn't run on Heroku. It runs on a test machine with 4 cores, and a Basic dyno shares its CPU with other people's apps. So it can tell me if a change made the app faster, and it'll catch a page that loads the whole database. It can't tell me what my dyno would do with 200 people.

Mine is long because it signs people in and mixes different pages. The core of it is small, and you can run this against your own app on your laptop:

```ruby
require 'net/http'

url = URI(ARGV.fetch(0, 'http://localhost:3000/'))
seconds = ARGV.fetch(1, '20').to_i
rate = 10 # pages a second

start = Time.now
pages = Array.new(rate * seconds) do |i|
  Thread.new do
    due = start + (i.to_f / rate)
    sleep([due - Time.now, 0].max)
    ok = begin
      Net::HTTP.get_response(url, 'X-Forwarded-Proto' => 'https').is_a?(Net::HTTPSuccess)
    rescue SystemCallError, SocketError, Timeout::Error, EOFError
      false # refused, hung up on or timed out
    end
    [((Time.now - due) * 1000).round, ok]
  end
end.map(&:value)

times = pages.map(&:first).sort
p95 = times[(times.size * 0.95).ceil - 1]
puts "95 of 100 pages came back within #{p95} ms, #{pages.count { |_, ok| !ok }} failed"
```

Give it a page that loads without signing in, because a redirect to the login page counts as failed here. Rails is a lot slower in development mode, so for numbers you can believe, run `bin/rails assets:precompile` and start the server with `RAILS_ENV=production` and a `DATABASE_URL` that points at a test database. It'll also want your secret key, and for a test `SECRET_KEY_BASE_DUMMY=1` makes one up. A lot of apps redirect to https in production, and the `X-Forwarded-Proto` header is there so yours doesn't.

The line to notice is `due`. The clock starts when the page should've been asked for, even if the test is running behind. If the test waited for each page before asking for the next, a slow app would get fewer requests and look better than it is. Fill the database first, too. Mine probably would've passed with 50 spots in it.

My own load test failed by a lot. The slowest 5 in 100 pages took 3.4 seconds or more, and the app used 561 MB, which is more than the dyno has.

Two pages were doing it. Discover shows you 20 things at a time, and to pick them it loaded every public spot in the database, about 5,000 of them, along with every angler. The Anglers page did the same with the anglers. In a small database that takes no time at all, so nobody noticed.

The failing specs went in first. They count what those two pages load, and they stayed red until neither page loaded every spot or every angler. For the spots, the fix was to ask the database for the newest 20 ids first, and only build those:

```
# before: builds every public spot, then keeps 20
spots = Spot.public_spots.to_a.sort_by(&:created_at).reverse.first(20)

# after: builds 20
ids = Spot.public_spots.order(created_at: :desc).limit(20).pluck(:id)
spots = Spot.where(id: ids).order(created_at: :desc)
```

If you only have one table, `limit(20)` on its own does it. Discover mixes spots with posts, so I get the ids and dates of both, merge them, and then build the ones that made the page.

Rails announces every batch of records it builds, so a test can count them. This one uses my app's names, so swap in your own page and model:

```ruby
RSpec.describe 'Discover', type: :request do
  it 'only builds the spots it shows' do
    owner = create(:user)
    create_list(:spot, 45, :public, users: [owner])
    sign_in create(:user)

    built = 0
    count = ->(*, info) { built += info[:record_count] if info[:class_name] == 'Spot' }
    ActiveSupport::Notifications.subscribed(count, 'instantiation.active_record') { get '/discover' }

    expect(response).to have_http_status(:ok)
    expect(built).to eq(20)
  end
end
```

My own version of this test said "at most 20" until I wrote this post. A page that failed to load would build none, and none is at most 20, so it would've passed. Now it's exactly 20, plus a check that the page loaded. It runs in a normal test suite, so I don't have to wait for a load test to find out somebody did it again.

The anglers were harder, because my app ranks them in Ruby, so it has to load the people it ranks. Now it only ranks the 500 who signed in most recently, and everybody else comes after them. Somebody who hasn't been here in months won't show up near the top, and I'm fine with that.

There's a gap I know about. Searching for an angler by name still loads all of them, and Discover still loads every public spot nearby if you share your location. My load test doesn't open either one yet.

Then I ran the same load test again. Now 95 of 100 pages come back within 127 ms, and the app uses 251 MB.

![Page times before and after, against the 500 ms goal](/blog/tdd-everything-heroku-load-testing/01-before-after.jpg)

Once it passed, I kept turning it up to see where it breaks. At 20 pages a second, which would be about 400 anglers online, it only just makes the goal. At 25 it can't keep up, and the slow pages take 5 seconds. These were shorter runs, 15 seconds each, so the first bar doesn't match the 127 ms from the 40-second one.

![How the app does as the pages per second go up](/blog/tdd-everything-heroku-load-testing/02-capacity.jpg)

The load test runs every night now on GitHub's machines, and on any pull request that touches those pages. There the same code was fine at 30 pages a second and fell over at 40. So don't read much into the exact number where yours breaks, because it depends on the machine. Compare runs from the same one.

## Product lesson learned

The easy answer to a slow app is to pay for a better server. The next one up, Standard-1X, is $25 a month and has the same half a gigabyte. I'd have been paying more, and Discover would still have been loading every spot in the database.

I do know what to buy now, though. When one dyno isn't enough, I need a different dyno plan and a bigger database plan at the same time, and the two-dyno check stays red until I have both.

## Technical lesson learned

I'm glad I had the 500 ms in a file before I saw the result. After seeing 3.4 seconds it's tempting to decide that 4 would be fine.

To do this for your own app, I'd start here:

1. Write down how many people you want online at once and how many seconds pass before each one opens another page. Divide the first by the second and you have pages a second.
2. Pick a p95 you'd be happy with as a user.
3. Fill a test database with as many rows as you hope to have in a year.
4. Run it on your laptop, once for each page you care about. Fix the slowest one and run it again.
5. Write down what your server has to look like, and check that too.

I still don't know how many people one dyno can handle. For that I'd need a second copy of the app on Heroku to test against, and I haven't paid for one yet.

The test also went easy on the app in one place. Spot2Fish has an AI fishing guide called Skipper that runs on Azure, and in this test nobody asked it anything. Part 3 is what happened when they did.
