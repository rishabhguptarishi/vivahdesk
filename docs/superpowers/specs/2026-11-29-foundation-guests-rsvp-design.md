# Wedding Manager: Foundation, Guests and RSVP (pieces 1 and 2)

Status: draft for approval. Date: 2026-11-29.
Items marked **(Call)** are decisions I made on the owner's behalf, not things they said. They are listed together at the end.

## 1. Intent and why

The owner wants a one-stop wedding manager for Indian weddings, as a website and as iOS/Android apps. The full product has seven pieces (foundation, guests and RSVP, vendors and menus, invitation builder, announcements and schedule, mobile apps with QR check-in, photo gallery). This document designs the first two. They are built together because a wedding with events and a guest list is the smallest thing that is useful on its own.

Who uses it:
- **Organizers** create and run a wedding. An organizer can be the bride, the groom, a parent, or a professional planner. Permissions are the same for all of them.
- **Guests** only ever receive a personal link. They never create an account or install anything.

Indian weddings shape the design:
- One wedding has several **events** (mehendi, haldi, sangeet, pheras, reception), each with its own date, venue, dress code and guest list.
- Invitations go to **households**, not individuals: one invite covers a family, with plus-ones and children.
- Two families share the planning, so the guest list is split by **side** (bride's, groom's).
- Sharing happens on **WhatsApp**, mostly from the organizer's own phone.
- Many RSVPs arrive by phone call, so organizers must be able to record an RSVP for a guest.
- Meal needs (veg, Jain, no onion/garlic) matter for catering headcounts.

## 2. Goals, non-goals, anti-goals

**Goals**
1. An organizer signs up, creates a wedding, adds events, builds a guest list, and sends every household a personal link, in about 15 minutes for 50 households.
2. A guest opens the link on a low-end phone over mobile data and RSVPs per person, per event, in under a minute.
3. The organizer sees accurate live headcounts by event, by side and by meal preference, and can export them.
4. Several organizers (for example both families and a planner) can work on one wedding.
5. Hindi and English for everything a guest sees, with the code ready for more languages.
6. Everything is mobile-first so that Hotwire Native can wrap it later (piece 6) without rework.

**Non-goals (this document)**
- Invitation builder and invitation images (piece 4).
- Vendors, bills, payments, budgets, event menus (piece 3).
- Broadcast messages, push notifications, schedule feed (piece 5).
- Native apps, QR check-in, offline mode (piece 6).
- Photo gallery (piece 7).
- Paid WhatsApp Business API and SMS sending. Sharing uses the organizer's own WhatsApp through a free share link.
- Many weddings under one planner account with client management. A planner can create or be added to individual weddings, nothing more.
- Languages other than English and Hindi.

**Anti-goals (a failure even if it technically works)**
- A guest being forced to make an account, enter a password, or install an app.
- One household ever seeing another household's names, phone numbers or answers.
- Headcounts that are stale, double-counted, or silently wrong.
- A guest page that is slow or heavy on a weak connection.

## 3. Constraints

- Ruby on Rails 8 with Hotwire (Turbo and Stimulus), PostgreSQL. Background jobs, cache and live updates use Rails 8's database-backed defaults (Solid Queue, Solid Cache, Solid Cable), so no Redis.
- Infrastructure must be free during build and pilot. Pilot hosting is Render's free tier with a free Postgres, which sleeps when idle and has a limited database life. The free tier is for building and demos only. **No real guest link is sent from a free-tier deployment**, because a sleeping server and an expiring database are not acceptable on a real wedding. Before the first real wedding the app moves to always-on hosting with a database that does not expire, and a scheduled database backup to R2 is part of the foundation work. The app must run from the standard Rails Dockerfile and read all config from environment variables so it can move to Fly.io, a VPS with Kamal, or Render's paid plan without code changes.
- The owner decided to skip payments for now.
- Guests are in India. Phone numbers default to +91 and are stored in E.164 format.
- All guest-facing strings and all organizer strings live in locale files. UI fonts must render Devanagari correctly.
- Guest data is personal data. India's Digital Personal Data Protection Act applies, so the design includes the ability to delete a wedding and all its data, a short privacy notice on the guest page, and minimal data collection. A legal review is needed before public launch (not part of this build).

## 4. Approaches considered

**How the product is built (decided in conversation).**
1. Web first, one responsive site only. Fastest, but weak for check-in and notifications later.
2. One Expo (React Native) codebase for app and web. Saves code, but the guest web pages and WhatsApp link previews are worse.
3. Next.js for web, React Native for apps, Supabase behind them. Best fit for free hosting, but two codebases and extra services for background jobs and file work.
4. **Chosen: Rails 8 and Hotwire for the site, Hotwire Native for the apps later.** One codebase, server-rendered guest pages with good link previews, and background jobs are built in. Trade-off: offline check-in is harder and will be a later native screen.

**How guests are identified (my analysis, chosen by me).**
1. Guests create accounts. Rejected: breaks the "zero friction" goal and many older guests will not do it.
2. One shared wedding link, guests pick their name and verify by phone OTP. Rejected for now: needs paid SMS, and a shared link lets anyone browse the guest list.
3. **Chosen: one unguessable personal link per household.** No account, works from WhatsApp, reveals only that household. Weakness: whoever has the link can answer for the household. Mitigated by letting the organizer revoke and regenerate a link, and by showing who last changed an RSVP.

## 5. The design

### 5.1 Tenancy and roles
A **Wedding** is the tenant. Every record below belongs to a wedding and is only ever reached through a wedding the current user is a member of. Cross-wedding access is an explicit test case.

A **Membership** links a user to a wedding with a role:
- `owner`: the creator. Can do everything, including inviting and removing organizers and deleting the wedding.
- `organizer`: can edit everything about events and guests, cannot manage members or delete the wedding.

A free-text "I am the…" label (bride, groom, parent, planner) is shown next to a member's name but does not change permissions. Roles are an enum so piece 3 can add a "can see money" permission.

Organizers invite others with a one-time invite link that is bound to the wedding, a role and the **invited email address**, and expires after 7 days. The invitee must sign in with that email to accept. A link that has been used, expired or opened with a different email is refused with a clear message. If the person is already a member the link does nothing and says so. **(Call)**

A wedding may have more than one `owner`. An owner can promote another member to owner, and the last remaining owner cannot be removed or demoted. A wedding with no owner is not allowed. **(Call)**

### 5.2 Login
Organizers need accounts. Login is passwordless through a one-time code sent by email (Rails 8's built-in authentication generator, adapted). Phone number is collected on the profile but not used to log in yet. Phone OTP over SMS is a later addition behind the same interface, once there is budget for SMS and DLT registration. **(Call)**

### 5.3 Data model

```
User ─< Membership >─ Wedding ─< Event
                         │
                         └─< Household ─< Guest
                                  │         │
                                  │         └─< Rsvp >── Event
                                  └─< EventInvitation >── Event
```

- **Wedding**: title, slug, time zone, default locale, date range, optional RSVP deadline, optional cover image, labels for the two sides (defaults "Bride's side" and "Groom's side").
- **Event**: wedding, name, kind (mehendi, haldi, sangeet, ceremony, reception, other), starts_at, ends_at, venue name, address, map link, dress code, notes, position, and a `visible_to_guests` flag so organizers can draft events privately.
- **Household**: wedding, display name ("Sharma family"), side (bride, groom, both), one contact phone, notes, `seats_allowed` (see below), `locale`, unguessable `token`, `link_shared_at`. A household is the unit that gets one link.
- **Guest**: household, name, age group (adult, child, infant), meal preference (veg, non-veg, Jain, no onion/garlic, other), dietary notes, optional phone.
- **EventInvitation**: household and event. Says which households are invited to which events. Default when creating a household is "all events"; organizers can bulk-edit.
- **Rsvp**: guest, event, status (`pending`, `attending`, `declined`), `responded_at`, `source` (`guest` or `organizer`), `last_changed_by` (a user or "guest link").

**Plus-ones.** `seats_allowed` is the number of people the household may bring, including named guests. If it is higher than the named guests, the guest page lets the respondent add named people up to that cap. Organizers see them like any other guest. A guest cannot raise the cap.

**RSVP rules.** Every invited guest of an invited household gets a `pending` RSVP row per invited event. A guest cannot answer for an event their household is not invited to. There is no "maybe" because organizers need firm numbers. **(Call)**

**Headcount definitions (one place in code, tested).**
- *Attending* = named guests with status `attending` for that event. This is the catering number.
- *Not yet responded* = named guests with `pending`, shown as its own bucket, never mixed into attending or declined.
- *Open seats* = `seats_allowed` minus named guests, shown separately as "possible extra" and never added to attending.
- Age groups are counted separately: adults, children, infants. Infants take a seat but are shown apart from the catering plate count; children are counted as children. Infants get an RSVP row (so attendance is recorded) but no meal field is required.
- By side: bride, groom and "both" are three separate buckets. A household is never counted in two buckets.
- "Households responded" = households where every named guest has a non-pending status for every invited event.
- Adding a guest or inviting a household to an extra event creates new `pending` rows. It never changes existing answers. The household then shows as "partly responded" until the new rows are answered. Plus-ones added through the guest page get RSVP rows for all of the household's invited events at the moment they are added. Removing an event invitation deletes its RSVP rows after confirmation. **(Call)**

**Who answers.** Anyone with the household link answers for every person in the household, children and infants included. That matches how families actually RSVP. **(Call)**

**RSVP deadline.** A date picked by the organizer, treated as 23:59:59 in the wedding's time zone. Guests are locked out after it. Organizers can always record or change RSVPs. **(Call)**

### 5.4 Organizer experience
1. **Create wedding**: title, dates, time zone, side labels, language. Lands on the dashboard.
2. **Dashboard**: countdown, event list, headcount summary (households invited and responded; attending per event; by side; adults, children; meal counts), recent RSVP activity.
3. **Events**: add, edit, reorder, hide. Duplicate-event helper for similar events.
4. **Guest list**:
   - Add a household with its guests on one form. A "paste a list of names" quick-add creates one household per line or per blank-line group.
   - CSV import from a downloadable template (household, guest, side, phone, age group, meal, events). Import shows a preview and row errors before saving.
   - Search and filter by side, RSVP status, event, meal, "link not shared".
   - Edit anything. Delete requires confirmation.
   - Export CSV of the current filter, including meal counts per event, for caterers.
5. **Share links**: each household row has "Send on WhatsApp", which opens WhatsApp with the household's phone and a prefilled, editable message in the household's language containing their link. It also offers "Copy link". The message template is editable per wedding. Tapping send records `link_shared_at`; organizers can also mark it manually. A "not yet shared" filter makes bulk sending manageable.
6. **Record an RSVP for a guest** (phone call or verbal): same RSVP form as the guest sees, marked `source: organizer`.
7. **Members**: owner invites and removes organizers.
8. **Delete wedding and export all data**: owner only, with confirmation. Export is a zip made in a background job (CSV files for events, households, guests and RSVPs, plus a JSON copy and the cover image) and emailed as a download link that expires. Deletion hides the wedding at once, then permanently removes the database rows and stored files (including images in R2) after 14 days, during which an owner can restore it. **(Call)**

### 5.5 Guest experience (`/i/:token`)
- No login. The page works on any device and is light (server-rendered, minimal JavaScript, small images).
- Shows the wedding title and cover image, the household's name, and only the events the household is invited to (and that are visible), with date, time, venue, map link, dress code.
- For each guest and event: attending or declined, plus meal preference and dietary notes. Adds named plus-ones up to `seats_allowed`.
- One submit saves everything. A confirmation screen summarises the answers. The guest can reopen the link and change answers until the RSVP deadline. After the deadline the form is read-only with a message to contact the organizers.
- Language toggle English or Hindi, defaulting to the household's language.
- Link preview (Open Graph) uses the wedding title, dates and cover image only. It never includes guest names.
- Pages are `noindex`, send no referrer, and rate-limited per IP and per token. Invalid or revoked tokens show a neutral "link not valid, contact the hosts" page with no wedding details.
- A short privacy notice explains what is stored and who sees it.

### 5.6 Security and correctness
- Tokens are 128-bit random values. The organizer can regenerate a household's token, which immediately kills the old link.
- All organizer queries go through the current wedding membership. Automated tests cover reading or editing another wedding's data.
- Headcounts are computed from RSVP rows in one place and tested against fixtures, including households with partial answers, declined events, and plus-ones.
- Concurrent edits: the guest form and an organizer edit can collide. Last write wins, but `last_changed_by` and `responded_at` are always updated so it is visible.
- Every RSVP change and every link regeneration is appended to a simple change log (who or "guest link", when, old and new value). The log is append-only and visible to organizers on a guest's page, so a wrong answer from a shared link can be traced and undone. **(Call)**

### 5.7 Foundation (piece 1 scope)
- Rails 8 app, PostgreSQL, Tailwind CSS, Turbo, Stimulus, import maps.
- Authentication, Wedding, Membership, invite links, Event CRUD.
- Locale files for English and Hindi, a language switcher, a Devanagari-capable font.
- Mobile-first layout with navigation designed to later sit inside a Hotwire Native shell.
- Dockerfile, health check, environment-variable config, deploy to Render free tier with free Postgres.
- Transactional email for login codes (free tier of an email service such as Resend; console output in development).
- Cover images via Active Storage: local disk in development, Cloudflare R2 (S3-compatible) in production.
- CI (GitHub Actions): tests, RuboCop, Brakeman.
- Tests with RSpec, FactoryBot, request specs for permissions and tokens, system specs for the main organizer and guest flows. **(Call)**

### 5.8 Built with the next pieces in mind
- `Guest` and `Household` have stable ids and the household token will become the basis of the QR code at check-in (piece 6). No attendance table yet.
- `Membership.role` can grow a money-visibility permission (piece 3).
- Events have `position` and times, so the schedule and menus (pieces 3 and 5) attach cleanly.
- Pages are rendered in a layout that works with Hotwire Native.

## 6. Left to the builder
Screen visuals and component library choices, exact column types and indexes, gem choices (for example pagination, CSV parsing, rate limiting), CSV column names, import error wording, the Hindi translations (the owner reviews them), email template wording, seed data, and how to structure the codebase.

## 7. Calls made by me (for the owner to check)
1. Login uses email one-time codes now; phone OTP later when SMS is affordable.
2. Two roles only (`owner`, `organizer`); planner is a label, not a permission level.
3. One personal link per **household**, not per person; the link is the only guest credential.
4. RSVP status is attending or declined, with no "maybe".
5. Meal preference is per guest, not per event.
6. Plus-ones use a `seats_allowed` cap that only organizers can change.
7. Guests can change answers until an optional deadline; after that it is read-only.
8. Hindi is a v1 guest-facing language; other languages are out of scope.
9. A single cover image per wedding is included (Cloudflare R2 in production), even though photos are piece 7.
10. CSV import and export are in v1; contact-picker import waits for the mobile app.
11. RSpec with FactoryBot for tests.
12. Sharing uses WhatsApp's free share link from the organizer's phone, with no WhatsApp Business API yet.
13. Wedding deletion and full data export are in v1 because of the data protection law.
14. Headcount rules: attending, pending and open seats are separate numbers; infants are shown apart from catering plates; "both" side is its own bucket (section 5.3).
15. Adding guests or events later never changes existing answers; it adds new pending rows.
16. Anyone with a household link answers for the whole household, children included.
17. The RSVP deadline is a date, end of day in the wedding's time zone; organizers are never locked out.
18. Organizer invites are bound to an email address; a wedding can have several owners but never none.
19. RSVP changes and link regenerations are kept in an append-only change log.
20. Wedding deletion has a 14-day restore window, then purges rows and stored files; export is an emailed zip.
21. No real guest links go out from the free-tier hosting; always-on hosting and scheduled database backups come before the first real wedding.
