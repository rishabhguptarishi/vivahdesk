# Deploying VivahDesk

The app is a standard Rails 8 Docker image (`Dockerfile`) that reads all of its
configuration from environment variables. It needs one PostgreSQL database (it
holds data, the job queue, the cache and cable), an SMTP account for email, and
an S3-compatible bucket (Cloudflare R2) for uploaded files and backups.

The queue, cache and cable all use that one database (the primary connection).
Their tables (`solid_queue_*`, `solid_cache_entries`, `solid_cable_messages`)
come from a regular migration, so `db:prepare` on an empty database creates
everything; there are no separate queue/cache/cable schema files or databases.
CI checks this against an empty Postgres.

There are two stages:

1. **Demo / pilot on free tiers** (Render + R2). Cheap and quick, but not for
   real guests. See [Free-tier limits](#free-tier-limits).
2. **Always-on hosting** before the first real wedding. See
   [Moving to always-on hosting](#moving-to-always-on-hosting).

## The rule: no real guest links from the free tier

Never send a real guest RSVP link from a free-tier deployment. The web service
sleeps and the free database expires, so a guest could open a link that is slow,
broken, or whose data has been deleted. With `DEMO_MODE=true` every organizer
page shows "Demo deployment. Do not send real invitations."

## Environment variables

Everything is set in the hosting dashboard (or `render.yaml` for non-secret
values). Never commit real values.

| Variable | Required | Purpose | Example |
| --- | --- | --- | --- |
| `RAILS_MASTER_KEY` | yes (secret) | Decrypts `config/credentials.yml.enc`. | contents of `config/master.key` |
| `SECRET_KEY_BASE` | alternative to the master key (secret) | Signs sessions and cookies. Generate with `bin/rails secret`. | 128 hex characters |
| `DATABASE_URL` | yes (secret) | PostgreSQL connection URL, used for data, queue, cache and cable. | `postgres://user:pass@host:5432/vivahdesk` |
| `APP_HOST` | yes | Public hostname, no protocol. Guest links and email links are built on it. **The app refuses to boot without it.** | `rsvp.example.com` |
| `APP_PROTOCOL` | no (default `https`) | Protocol for those links. | `https` |
| `DEMO_MODE` | no | `true` shows the demo banner on organizer pages. Set it on any free-tier deployment. | `true` |
| `SOLID_QUEUE_IN_PUMA` | yes on a single-container host | Runs background jobs (emails, exports, backups, purge) inside the web process. | `true` |
| `MAIL_FROM` | yes in production | Sender address; must be allowed by your SMTP account. | `VivahDesk <noreply@mail.example.com>` |
| `SMTP_ADDRESS` | yes | SMTP server host. | `smtp.example-mail.com` |
| `SMTP_PORT` | no (default `587`) | SMTP port (STARTTLS). | `587` |
| `SMTP_USERNAME` | yes | SMTP login. | `apikey-or-username` |
| `SMTP_PASSWORD` | yes (secret) | SMTP password or API key. | |
| `R2_ACCESS_KEY_ID` | yes | Cloudflare R2 API token key id (Object Read and Write on the bucket). | |
| `R2_SECRET_ACCESS_KEY` | yes (secret) | The matching secret. | |
| `R2_BUCKET` | yes | Bucket for uploads and `backups/`. | `vivahdesk` |
| `R2_ENDPOINT` | yes | The account's S3 endpoint. | `https://<account-id>.r2.cloudflarestorage.com` |
| `ANTHROPIC_API_KEY` | no (secret) | Turns on Ask (organizers and guests), which calls the Anthropic API with model `claude-opus-5-5`. Ask is hidden everywhere while this is empty. See [Ask](#ask-anthropic). | |
| `VAPID_PUBLIC_KEY` | no | Public half of the push key pair. Push reminders are off unless all three `VAPID_*` values are set. See [Push reminders](#push-reminders-and-whatsapp). | |
| `VAPID_PRIVATE_KEY` | no (secret) | Private half of the pair. | |
| `VAPID_SUBJECT` | no | Contact for push services, a `mailto:` or `https:` URL. | `mailto:ops@example.com` |
| `WHATSAPP_PROVIDER` | no (default `Whatsapp::LogOnly`) | Class name of the WhatsApp driver (see `app/services/whatsapp/provider.rb`). The default sends nothing and only logs a redacted line. | `Whatsapp::LogOnly` |
| `WHATSAPP_REMINDER_TEMPLATE` | no (default `event_reminder`) | Name of the approved WhatsApp template the reminder uses. Its four values are: event, time, venue, guest link. | `event_reminder` |
| `WHATSAPP_VENUE_CHANGE_TEMPLATE` | no (default `venue_changed`) | Name of the approved WhatsApp template sent to coming families when the wedding address changes. Its three values are: wedding, new address, guest link. | `venue_changed` |
| `OTP_SENDER` | no (default `Otp::Msg91Sender`) | Class that sends guest login codes. Development and test always log the code instead. | `Otp::Msg91Sender` |
| `MSG91_AUTH_KEY` | yes (secret) | MSG91 account key. Families can't log in by phone without it. | |
| `MSG91_SMS_TEMPLATE_ID` | no | DLT-approved MSG91 Flow template for SMS codes. SMS codes are off without it. | |
| `MSG91_WHATSAPP_NUMBER` | no | MSG91 WhatsApp sender number. WhatsApp codes need this and the template below. | `919876543210` |
| `MSG91_WHATSAPP_TEMPLATE` | no | Approved WhatsApp authentication template name. | |
| `GOOGLE_MAPS_BROWSER_KEY` | no | Browser key with Places API (New) and Maps JavaScript API, restricted by HTTP referrer to `APP_HOST`. Address fields are plain text boxes without it. | |
| `TRUSTED_PROXIES` | no | Comma-separated IPs or CIDR ranges of your reverse proxy when it has public addresses. See [Trusted proxies](#trusted-proxies). | `203.0.113.0/24,2001:db8::/32` |
| `RAILS_LOG_LEVEL` | no (default `info`) | Log verbosity. | `info` |
| `RAILS_MAX_THREADS` | no (default `3`) | Threads per process and database pool size. | `3` |
| `WEB_CONCURRENCY` | no | Puma worker processes. | `1` |
| `JOB_CONCURRENCY` | no (default `1`) | Solid Queue worker processes. | `1` |
| `PORT` | no (default `3000`) | Port Puma listens on behind Thruster. | `3000` |

Emails (login codes, member invites, wedding exports) are sent over SMTP.
Uploaded files and database backups go to R2; development and tests use local
disk.

### APP_HOST is needed for every production command

`APP_HOST` is checked at boot in production, so **every** command that boots the
app in production needs it set, including `bin/rails console`, `bin/rails runner`,
`bin/rails db:migrate` and one-off jobs. Without it you get
`AppHost::Missing: APP_HOST is required in production`. (Asset precompilation in
the Docker build sets `SECRET_KEY_BASE_DUMMY=1` and skips the check.)

```sh
APP_HOST=rsvp.example.com bin/rails console
```

## Push reminders and WhatsApp

Event-start reminders go out through Web Push and, for households that opted
in, WhatsApp. A reminder is sent at most once per event, channel and household,
only to attending households. A reminder is not retried if every push for it fails (at most once, by design).

Generate the VAPID key pair once, with the `web-push` gem, and keep it: changing
it later silently disconnects every guest's existing subscription.

```sh
APP_HOST=rsvp.example.com bin/rails runner 'k = WebPush.generate_key; puts k.public_key, k.private_key'
```

The first line is `VAPID_PUBLIC_KEY`, the second `VAPID_PRIVATE_KEY`. Set
`VAPID_SUBJECT` to `mailto:you@example.com`. All three are set in the hosting
dashboard (`sync: false` in `render.yaml`).

WhatsApp: the default driver only logs. To send for real, add a driver class
that implements `send_template(to:, template:, params:, locale:)`, register and
approve the template (with the four values above, in English and Hindi) with the
provider, then set `WHATSAPP_PROVIDER` and `WHATSAPP_REMINDER_TEMPLATE`. A
misspelled class name is logged once per run and WhatsApp is skipped; nothing
is marked as sent.

## Ask (Anthropic)

Ask answers organizers' and guests' questions from the wedding's own data. A
guest only ever sees answers about their own household. Set `ANTHROPIC_API_KEY`
to enable it; it is never called in tests. **Before launch, do one real smoke
test with a real key**: ask one organizer question and one guest question
(for example "Who has not replied yet?" and "When does the haldi start?") and
confirm the answers arrive, in both English and Hindi.

## Render free-tier demo

1. Create a Cloudflare R2 bucket and an API token limited to it. Note the key
   id, secret and the S3 endpoint.
2. Create an SMTP account with a transactional email provider and verify a
   sender address or domain.
3. In Render: New, Blueprint, pick this repository. It reads `render.yaml`
   (one free web service plus one free Postgres).
4. Change `APP_HOST` in `render.yaml` to the service's real hostname.
5. Fill in the secrets Render asks for (`RAILS_MASTER_KEY`, `SECRET_KEY_BASE`,
   `MAIL_FROM`, the `SMTP_*` and `R2_*` values).
6. Deploy. The container runs `db:prepare` on start, so the schema is created
   automatically.

If Render does not detect the port, set `PORT=3000` and use Thruster's default
(the image already exposes port 80 through Thruster).

### Free-tier limits

- **The web service sleeps** after a period without traffic; the first request
  afterwards takes tens of seconds, and scheduled jobs (including the nightly
  backup and the 3am purge) only run while it is awake.
- **The free Postgres expires** (Render deletes free databases after a fixed
  period; check Render's current terms). Nightly backups to R2 are the only
  copy that outlives it.
- Limited CPU and memory; fine for a demo, not for a wedding week.

## Backups

`DatabaseBackupJob` runs every night at 2am (UTC) from `config/recurring.yml`.
It runs `pg_dump` (the connection reaches it through environment variables, so
the URL and password never show up in process lists or logs), gzips the dump,
uploads it to the R2 bucket as `backups/YYYY-MM-DD-HHMM.sql.gz` (UTC), then
deletes all but the newest 14 backups. A failed dump raises, so the failure is
visible in Solid Queue's failed jobs. Run it on demand with:

```sh
APP_HOST=... bin/rails runner 'DatabaseBackupJob.perform_now'
```

### Restoring a backup from R2

Use a machine with `postgresql-client` and the `aws` CLI (R2 is S3-compatible).
Restore into an empty database; never into one you still need.

```sh
export AWS_ACCESS_KEY_ID=<R2_ACCESS_KEY_ID> AWS_SECRET_ACCESS_KEY=<R2_SECRET_ACCESS_KEY> AWS_DEFAULT_REGION=auto
aws s3 ls s3://<bucket>/backups/ --endpoint-url <R2_ENDPOINT>
aws s3 cp s3://<bucket>/backups/2027-03-04-0200.sql.gz . --endpoint-url <R2_ENDPOINT>
gunzip 2027-03-04-0200.sql.gz
createdb vivahdesk_restored
psql vivahdesk_restored < 2027-03-04-0200.sql
```

Then point `DATABASE_URL` at the restored database and start the app. Uploaded
files are in the same bucket and are not part of the SQL dump.

## Trusted proxies

Guest links are rate limited per client IP. Behind a reverse proxy the app must
know which hops are proxies, or every guest shares the proxy's address (or a
forged `X-Forwarded-For` picks the counter). Loopback and private ranges
(10.x, 172.16-31.x, 192.168.x, fc00::/7) are trusted by default, which covers
most platforms. If your host's proxy connects from **public** addresses, list
them in `TRUSTED_PROXIES`:

```sh
TRUSTED_PROXIES=203.0.113.0/24,2001:db8::/32
```

This is applied both to Rails (`config.action_dispatch.trusted_proxies`) and to
the Rack client-IP lookup the rate limiter uses (`config/initializers/trusted_proxies.rb`).
A malformed entry stops the app at boot. To verify, open a guest link and
check that the `guest/ip` throttle counts your own address, not the proxy's.

## Moving to always-on hosting

Do this before the first real wedding, and before any real guest link is sent.

1. Pick a host that does not sleep and keeps its database:
   - **Render paid**: change the web service and database plans to paid ones in
     `render.yaml` (Starter or above), and remove `DEMO_MODE`.
   - **Fly.io, Mumbai (`bom`)**: `fly launch` from the Dockerfile, a Fly
     Postgres or managed Postgres, secrets with `fly secrets set`. Good latency
     for guests in India.
   - **A VPS with Kamal**: edit `config/deploy.yml` (server IP, `proxy.host`,
     registry, image name), put the variables above under `env`, point a managed
     or self-run Postgres at `DATABASE_URL`, then `bin/kamal setup`.
2. Migrate the data: restore the latest R2 backup into the new database (see
   above), or start fresh.
3. Set `APP_HOST` to the final domain, and keep `DEMO_MODE` unset.
4. Confirm a backup runs and appears in `backups/`, and that you can restore it.
5. Send a test login code and an invite to yourself.

## Export and import limits

The wedding export (a zip of CSV files) is for safekeeping and spreadsheets, not
a full restore. The guest CSV import reads only the columns it understands:

- `main_contact` and `response` are exported but not imported (set them in the
  app after import).
- Member phone numbers are not in the CSV; only the household phone is.
- Push subscriptions are exported as household, created time and endpoint host
  only (never keys or full endpoints); reminders and Ask questions are exported
  for reference and are not importable.

## Pre-launch checklist

- [ ] Hindi copy reviewed by a native speaker (the Hindi locale file is marked
      as needing owner review), including the reminder wording ("शाम 6:00 बजे")
      and the Ask messages.
- [ ] Owner decision pending: whether guests may see answers about other
      guests (guest-to-guest Ask visibility). Today a guest's Ask sees only
      their own household.
- [ ] One real Ask smoke test with `ANTHROPIC_API_KEY` set (see
      [Ask](#ask-anthropic)).
- [ ] VAPID keys generated and set; a real push reminder received on Android
      and on an iPhone with the page added to the Home Screen.
- [ ] Legal review of how guest personal data is handled under India's Digital
      Personal Data Protection (DPDP) Act: notice and consent wording, retention
      (deleted weddings are purged after 14 days), and who may access exports.
- [ ] `TRUSTED_PROXIES` set if the proxy uses public addresses, and the guest
      link rate limit checked against a real client IP.
- [ ] `APP_HOST` is the final domain; `DEMO_MODE` is unset.
- [ ] SMTP sender (SPF, DKIM, DMARC) verified for the `MAIL_FROM` domain.
- [ ] Backups confirmed in R2 and a restore rehearsed.
- [ ] If SMS or WhatsApp sending is ever added: register the sender ID and
      message templates with the DLT platform required for commercial SMS in
      India before sending.
