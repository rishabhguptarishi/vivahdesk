# VivahDesk

**Run the whole wedding from one place.**

VivahDesk is a workspace for running an Indian wedding. The bride's and groom's families and the wedding planner organize everything together. Guests take part through a personal link, with no account or app install needed. It works in English and Hindi.

## What it does today

**For organizers**
- Create a wedding and invite co-organizers (owner and organizer roles). Sign in with a 6-digit email code, with no passwords.
- Add events (haldi, mehendi, sangeet, wedding, reception…) with venue and start time.
- Add a food menu for each event that every guest can see.
- Build the guest list by household: quick add, CSV import and export, filters, and family notes.
- See headcounts, who is coming, and a travel schedule of arrivals and departures for room allocation and pickups.
- Share invite links on WhatsApp, and regenerate a link if it leaks.
- Send automatic reminders before each event starts, by web push and WhatsApp.
- Use **Ask**: plain-language questions such as "who arrives on the 12th?" or "how many people are coming from Jaipur?"
- Export the whole wedding's data, or delete the wedding and all its data.

**For guests (via their link)**
- Say whether the family will attend the wedding, and add everyone coming with them. There is no limit; the organizer reviews the list.
- Give arrival and departure dates, approximate times and mode of transport (own car, train, flight, bus or other). Some family members can have their own travel details.
- See the schedule and menus, add events to Google Calendar or download a calendar file, and turn on reminders.
- Ask questions about their own invitation.

## Tech stack

Ruby 4.0.10 · Rails 8.1 · PostgreSQL 17 · Hotwire (Turbo + Stimulus) · Tailwind CSS · Solid Queue / Cache / Cable (no Redis) · RSpec · Cloudflare R2 for files · Web Push (VAPID) · Claude API for Ask

## Getting started

```sh
docker compose up -d db   # Postgres 17 on localhost:5433
bin/setup --skip-server   # installs gems, prepares the database
bin/dev                   # runs the app at http://localhost:3000
```

In development, emails are not sent; the login code email appears in the server log.

Development and test read `DATABASE_HOST`, `DATABASE_PORT`, `DATABASE_USERNAME` and `DATABASE_PASSWORD`; the defaults match `docker-compose.yml`. Production reads `DATABASE_URL`.

## Checks

```sh
bundle exec rspec                 # tests
bundle exec rubocop               # style
bin/brakeman --no-pager           # security scan
bundle exec i18n-tasks missing    # English and Hindi keep the same keys
bundle exec i18n-tasks unused
```

CI runs all of these on every push.

## Deploying

See [docs/deploy.md](docs/deploy.md) for environment variables, Render and Kamal setup, R2 storage, backups and restore.

## Roadmap

Next up: vendors and budget, invitation builder, announcements, mobile apps with QR check-in, photo gallery, and wedding website. See [docs/superpowers/roadmap.md](docs/superpowers/roadmap.md).

## Before launch

- Native-speaker review of the Hindi text
- Choose a WhatsApp Business provider (reminders are only logged for now)
- Legal review of data handling under India's DPDP Act
- Always-on hosting and tested backups
