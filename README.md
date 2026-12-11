[![CI](https://github.com/scottmascio2115/spot2fish_v7/actions/workflows/ci.yml/badge.svg)](https://github.com/scottmascio2115/spot2fish_v7/actions/workflows/ci.yml)

# Spot2Fish

Spot2Fish is a social app for anglers. Save the places you fish, log what you
catch, plan trips with friends, and ask Skipper, an AI fishing guide, for help
reading the water. It runs on the web and as a native iOS app.

This repository is the source code for the product. It is shared so people can
see how the app is built; it is not set up as a self-hosted project.

## Features

### Spots and trips
- **Fishing spots.** Drop a pin, name it, and add notes. Each spot card shows its
  town and state and a small map.
- **Privacy for honey holes.** A spot is private, shared with chosen friends, or
  public. People who don't own a spot only ever see approximate coordinates, so a
  public spot doesn't give away its exact location.
- **Mark Spot.** One tap saves a spot where you're standing; name it and fill
  in the details later.
- **Trips.** Group spots into a trip, invite other anglers, and get a trip summary.

### Catches and trophies
- **Logbook.** Record each catch with species, length, weight, bait, conditions,
  photo, and spot. Catches are
  private by default; mark one public to share it with your crew.
- **Trophy Case.** The longest and heaviest public catch for every species earns a
  trophy, awarded automatically.
- **Species catalog.** Pages for each fish, with tips and the public spots where
  it has been caught.

### Social
- **Fishing Crew feed.** A home feed of posts, catches, trophies, and spots from
  the anglers you follow, mixed with fishing videos.
- **Discover and Anglers.** Browse public activity and find other anglers to follow.
- **Posts, likes, comments, and recasts.** Share reports and links (with rich
  previews), react, and resurface posts to your own crew.
- **Profiles and avatars.** Upload a photo or pick a preset avatar.
- **Starter feed.** House personas post real public access points and on-topic
  fishing videos so new anglers never land on an empty feed.

### Skipper, the AI fishing guide
- Chat with Skipper about techniques, species, conditions, and your saved spots.
- Daily usage limits for guests and members keep it affordable.

### Safety and moderation
- **Report and block.** Anything in the feed can be reported, and a reported item
  is hidden until a moderator reviews it. Blocking someone cuts all contact.
- **Photo moderation.** Uploaded photos are screened automatically for unsafe content.
- **Admin tools.** A moderation queue, plus dashboards for usage, engagement,
  growth, and AI spend.

### Public pages
- Crawlable species pages, a directory of public spots by state, a spot finder,
  best-times-to-fish guides, and an FAQ.

### iOS app
- A native shell around the web app, with native tabs, location, a MapKit spot
  picker, camera uploads, and push notifications.

## Tech stack

| Area | Tools |
| --- | --- |
| Web app | Ruby 3.3, Rails 8, PostgreSQL |
| Frontend | Server-rendered ERB, Hotwire (Turbo + Stimulus), Material Design 3 styles in SCSS, esbuild |
| Maps | Leaflet with OpenStreetMap tiles; reverse geocoding for spot locations |
| AI | Azure OpenAI (Skipper); Azure AI Content Safety (photo moderation) |
| Accounts | Devise |
| Background work | Active Job on Solid Queue (Postgres-backed, run inside Puma); Redis for caching and Action Cable |
| iOS | Swift, Hotwire Native, MapKit, APNs push |
| Admin charts | Chartkick with Chart.js |
| Quality | RSpec, FactoryBot, Vitest, Playwright, RuboCop, Brakeman, Prosopite (N+1 checks) |
| Monitoring and protection | Sentry, rack-attack |

## Development process

Much of the recent work on Spot2Fish was built with Claude Code. The
`.claude/` folder and `docs/agent_workflow.md` hold the agents and skills behind
that workflow, and `work/` holds their drafts and notes.
