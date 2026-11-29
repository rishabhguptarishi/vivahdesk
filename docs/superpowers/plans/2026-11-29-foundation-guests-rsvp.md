# Wedding Manager: Foundation, Guests and RSVP Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a Rails web app where organizers create a wedding with events and a guest list, share a personal link per household on WhatsApp, and guests RSVP with no account.

**Architecture:** One Rails 8 monolith (Hotwire, server-rendered). A Wedding is the tenant; every organizer query goes through the current user's membership. Guests reach the app only through an unguessable per-household token. Headcounts and RSVP writes live in two service objects so the rules exist in one place.

**Tech Stack:** Ruby on Rails 8, PostgreSQL, Hotwire (Turbo, Stimulus), Tailwind CSS, importmap, Solid Queue/Cache/Cable, Active Storage, RSpec, FactoryBot, phonelib, i18n-tasks, RuboCop, Brakeman, Docker.

**Spec:** `docs/superpowers/specs/2026-11-29-foundation-guests-rsvp-design.md` (section numbers below refer to it). Build in a new git repo `wedding-manager/`; copy `docs/` into it first.

## Global Constraints

- Rails 8 with Hotwire and PostgreSQL. Background jobs, cache and live updates use Solid Queue, Solid Cache, Solid Cable. No Redis.
- Infrastructure is free during build and pilot. The app runs from the standard Rails Dockerfile and reads all config from environment variables.
- No real guest link is sent from a free-tier deployment.
- Phone numbers default to +91 and are stored in E.164 format.
- All guest-facing and organizer strings live in locale files (English and Hindi only). Fonts must render Devanagari.
- Household tokens are 128-bit random values.
- RSVP status is `pending`, `attending` or `declined`. There is no "maybe".
- The RSVP deadline is a date, treated as 23:59:59 in the wedding's time zone. Organizers are never locked out.
- Deleting a wedding hides it at once and purges rows and stored files after 14 days.
- Tests use RSpec and FactoryBot. CI runs tests, RuboCop and Brakeman.
- Every organizer query is scoped through a wedding the current user is a member of.

## Review Focus

1. Hindi (Devanagari) and very long names in the guest list, and CSV files with a byte-order mark or Excel encoding: names survive import and export unchanged (Task 9).
2. Phone numbers typed as `98765 43210`, `+91-98765-43210`, `09876543210`: all become the same E.164 value and a working WhatsApp link (Task 10).
3. A household with no guests, or invited to no events: no crash, counted correctly, guest page shows a friendly message (Tasks 6, 8, 11).
4. A guest who double-submits, or two relatives submitting at once, at the seat cap: no duplicate plus-ones, no cap overrun (Task 11).
5. A late-evening event and a deadline day in a non-IST wedding time zone: the right day shows and the boundary is the end of the wedding-zone day (Tasks 5, 11).

## File Structure

- `app/models/`: `user.rb`, `login_code.rb`, `wedding.rb`, `membership.rb`, `member_invite.rb`, `event.rb`, `household.rb`, `guest.rb`, `event_invitation.rb`, `rsvp.rb`, `rsvp_change.rb`, `current.rb`
- `app/services/`: `rsvps/sync.rb`, `rsvps/record.rb`, `headcount.rb`, `guests/csv_import.rb`, `guests/csv_export.rb`, `whatsapp_link.rb`, `phone_number.rb`, `weddings/exporter.rb`
- `app/controllers/`: organizer controllers under `weddings/` (events, households, members, shares, imports, exports); `sessions_controller.rb`; `guest/rsvps_controller.rb` (public, token based)
- `app/controllers/concerns/`: `authentication.rb`, `wedding_scoped.rb`
- `config/locales/`: `en.yml`, `hi.yml`, plus per-area files
- `spec/`: `models`, `services`, `requests`, `system`, `factories`

---

### Task 1: App skeleton, CI and i18n base

**Files:**
- Create: the Rails app (`rails new wedding_manager --database=postgresql --css=tailwind --skip-test`), `spec/requests/health_spec.rb`, `.github/workflows/ci.yml`, `config/locales/hi.yml`
- Modify: `Gemfile`, `config/application.rb`, `app/views/layouts/application.html.erb`

**Interfaces:**
- Produces: `I18n.available_locales == [:en, :hi]`; `ApplicationController#set_locale` (reads `params[:locale]`, then `Current.user.locale`, then `en`); mobile-first layout with a `yield :nav` slot and viewport meta tag; Devanagari-capable font (Noto Sans Devanagari).

- [ ] **Step 1: Write the failing test** in `spec/requests/health_spec.rb`: `get "/up"` returns 200; `I18n.available_locales` equals `[:en, :hi]`.
- [ ] **Step 2: Run** `bundle exec rspec spec/requests/health_spec.rb`. Expected: FAIL (no rspec setup).
- [ ] **Step 3: Generate the app, add `rspec-rails`, `factory_bot_rails`, `phonelib`, `i18n-tasks`, `rubocop-rails-omakase`, `brakeman`; run `rails g rspec:install`; configure locales and `set_locale`; add the layout and font.**
- [ ] **Step 4: Add `.github/workflows/ci.yml`** running `bin/rubocop`, `bin/brakeman -q`, `bundle exec i18n-tasks missing`, `bundle exec rspec` against a Postgres service.
- [ ] **Step 5: Run** `bundle exec rspec`. Expected: PASS.
- [ ] **Step 6: Commit** `feat: rails 8 skeleton with rspec, ci and i18n base`

### Task 2: Passwordless login

**Files:**
- Create: `app/models/user.rb`, `app/models/login_code.rb`, `app/controllers/sessions_controller.rb`, `app/mailers/login_code_mailer.rb`, views, `spec/models/login_code_spec.rb`, `spec/requests/sessions_spec.rb`
- Modify: `app/controllers/concerns/authentication.rb` (from `bin/rails generate authentication`, with password handling removed)

**Interfaces:**
- Produces: `User(email:string unique, name:string, phone:string, locale:string)`; `LoginCode.issue_for(email) -> String` (6-digit plain code, stores a digest, expires in 10 minutes); `LoginCode.verify(email:, code:) -> User | nil` (creates the user on first success; max 5 attempts per code; one use); `Current.user`; `require_authentication` before-action; `allow_unauthenticated_access`.

- [ ] **Step 1: Write failing tests** for: `verify` returns the user for the right code; returns nil for a wrong code; nil after 10 minutes; nil on reuse; nil after 5 wrong attempts; request spec that posting an email sends one mail containing the code and posting email+code sets a session; the sessions create action is rate limited (`rate_limit to: 5, within: 1.minute`).
- [ ] **Step 2: Run** `bundle exec rspec spec/models/login_code_spec.rb spec/requests/sessions_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** the models, controller and mailer. Store `code_digest` with `BCrypt` or `Digest::SHA256` plus a per-code salt.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: passwordless email-code login`

### Task 3: Wedding, membership and tenancy

**Files:**
- Create: `app/models/wedding.rb`, `membership.rb`, `app/controllers/concerns/wedding_scoped.rb`, `app/controllers/weddings_controller.rb`, views, `spec/models/wedding_spec.rb`, `spec/requests/tenancy_spec.rb`

**Interfaces:**
- Consumes: `Current.user`, `require_authentication` (Task 2).
- Produces: `Wedding(title, slug unique, time_zone, default_locale, starts_on, ends_on, rsvp_deadline_on:date, bride_side_label, groom_side_label, whatsapp_template:text, discarded_at, cover_image attachment)`; `Wedding.kept`; `Wedding#deadline_at -> Time | nil` (end of `rsvp_deadline_on` in `time_zone`); `Wedding#rsvp_open? -> Boolean`; `Wedding#side_label(side) -> String`; `Membership(user, wedding, role: owner|organizer, label)`; `Current.wedding`, `Current.membership`; `WeddingScoped` concern (`set_wedding` looks the wedding up only through `Current.user.weddings.kept`, 404 otherwise; `require_owner!`).

- [ ] **Step 1: Write failing tests:** creating a wedding makes the creator an `owner`; `get /weddings/:id` for a wedding the user is not a member of returns 404; an `organizer` calling an owner-only action gets 403; `deadline_at` for `rsvp_deadline_on = 2027-02-10` in `Asia/Kolkata` equals `2027-02-10 23:59:59 +05:30`; `rsvp_open?` is false one second after that and true one second before; `rsvp_open?` is true when no deadline is set.
- [ ] **Step 2: Run** `bundle exec rspec spec/models/wedding_spec.rb spec/requests/tenancy_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** models, migrations, controller (new, create, show, index) and the `WeddingScoped` concern. Cover image uses Active Storage on local disk.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: weddings, memberships and tenancy scoping`

### Task 4: Members and invites

**Files:**
- Create: `app/models/member_invite.rb`, `app/controllers/weddings/members_controller.rb`, `app/controllers/member_invites_controller.rb`, mailer, views, `spec/models/member_invite_spec.rb`, `spec/requests/members_spec.rb`

**Interfaces:**
- Consumes: `WeddingScoped#require_owner!` (Task 3).
- Produces: `MemberInvite(wedding, email, role, token, expires_at, accepted_at, invited_by)`; `MemberInvite#accept!(user) -> Membership` (raises `MemberInvite::Invalid` if used, expired, or `user.email` differs, case-insensitively); `Membership#last_owner? -> Boolean`; routes `POST /weddings/:id/member_invites`, `GET /member_invites/:token`, `PATCH /weddings/:id/members/:id` (promote), `DELETE` (remove).

- [ ] **Step 1: Write failing tests:** accept with the right email creates a membership; used, expired (8 days) and wrong-email invites raise; an existing member opening the link gets a "you're already a member" message and no duplicate; the last owner cannot be removed or demoted; promoting an organizer makes two owners; an organizer cannot invite or remove.
- [ ] **Step 2: Run** `bundle exec rspec spec/models/member_invite_spec.rb spec/requests/members_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** the model, controllers and invite mailer (link valid 7 days).
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: organizer invites, promotion and removal`

### Task 5: Events

**Files:**
- Create: `app/models/event.rb`, `app/controllers/weddings/events_controller.rb`, views, `spec/models/event_spec.rb`, `spec/requests/events_spec.rb`

**Interfaces:**
- Consumes: `WeddingScoped` (Task 3).
- Produces: `Event(wedding, name, kind: mehendi|haldi|sangeet|ceremony|reception|other, starts_at, ends_at, venue_name, address, map_url, dress_code, notes, position, visible_to_guests)`; `Event#duplicate -> Event` (unsaved copy named "<name> (copy)", hidden); `Event#move_to(position) -> void`; `Event#local_starts_on -> Date` (date in the wedding time zone); `Wedding#events` ordered by `position`.

- [ ] **Step 1: Write failing tests:** create/edit/destroy through the organizer UI; `move_to(1)` reorders without gaps; `duplicate` is hidden; an event at `2027-02-09 23:00 +05:30` in an `Asia/Kolkata` wedding has `local_starts_on == Date.new(2027, 2, 9)`, and the same instant in an `America/New_York` wedding shows `2027-02-09` 12:30 local, not the IST date; another wedding's events are not reachable (404).
- [ ] **Step 2: Run** `bundle exec rspec spec/models/event_spec.rb spec/requests/events_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** with ordinary Rails forms; reordering uses up/down buttons posting `move_to`.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: events with ordering and time zones`

### Task 6: Households, guests and RSVP rows

**Files:**
- Create: `app/models/household.rb`, `guest.rb`, `event_invitation.rb`, `rsvp.rb`, `app/services/rsvps/sync.rb`, `spec/models/household_spec.rb`, `spec/services/rsvps/sync_spec.rb`, factories

**Interfaces:**
- Consumes: `Event` (Task 5).
- Produces: `Household(wedding, name, side: bride|groom|both, phone, notes, seats_allowed, locale, token, link_shared_at, discarded_at)` with a unique 128-bit URL-safe `token` generated on create; `Household#open_seats -> Integer` (`[seats_allowed - guests.count, 0].max`); `Guest(household, name, age_group: adult|child|infant, meal_preference: veg|non_veg|jain|no_onion_garlic|other, dietary_notes, phone)`; `EventInvitation(household, event)`; `Rsvp(guest, event, status: pending|attending|declined, responded_at, source: guest|organizer, last_changed_by)`; `Rsvps::Sync.call(household) -> void` (creates missing `pending` rows for guest x invited event; deletes rows for events no longer invited; never changes existing statuses).

- [ ] **Step 1: Write failing tests:** a new household gets a 22+ character unique token; `Sync` creates 2 guests x 3 events = 6 pending rows; adding a guest then syncing adds only that guest's rows and leaves an `attending` row `attending`; removing an `EventInvitation` then syncing deletes its rows; a household with no guests or no invitations syncs without error and creates nothing; `open_seats` is 2 when `seats_allowed` is 5 and 3 guests exist.
- [ ] **Step 2: Run** `bundle exec rspec spec/models/household_spec.rb spec/services/rsvps/sync_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** models, migrations (unique index on `token`, on `[guest_id, event_id]`) and `Sync`. Call `Sync` from `after_commit` on `Guest` and `EventInvitation` changes.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: households, guests, invitations and rsvp rows`

### Task 7: Recording RSVPs and the change log

**Files:**
- Create: `app/models/rsvp_change.rb`, `app/services/rsvps/record.rb`, `spec/services/rsvps/record_spec.rb`
- Modify: `app/models/household.rb`

**Interfaces:**
- Consumes: `Rsvp`, `Household` (Task 6).
- Produces: `RsvpChange(wedding, rsvp:nullable, household, kind: rsvp|token_regenerated, actor_label, old_value, new_value)` (append-only: `readonly?` is true once persisted); `Rsvps::Record.call(guest:, event:, status:, source:, actor:) -> Rsvp` (`actor` is a `User` or the symbol `:guest_link`; sets `responded_at`, `source`, `last_changed_by`; writes one `RsvpChange` only when the status actually changes; raises `Rsvps::NotInvited` if the guest's household is not invited to the event); `Household#regenerate_token!(actor:) -> void` (new token, writes a `token_regenerated` change, old token no longer resolves).

- [ ] **Step 1: Write failing tests:** pending to attending writes one change with old `pending`, new `attending`; recording the same status again writes none; recording for an event the household is not invited to raises `NotInvited`; an organizer actor stores `source: organizer` and the user's name as `actor_label`; updating a persisted `RsvpChange` raises; `regenerate_token!` changes the token and logs it.
- [ ] **Step 2: Run** `bundle exec rspec spec/services/rsvps/record_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** `Record` inside a transaction with `rsvp.with_lock`.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: rsvp recording with append-only change log`

### Task 8: Headcount and dashboard

**Files:**
- Create: `app/services/headcount.rb`, `app/controllers/weddings/dashboards_controller.rb`, view, `spec/services/headcount_spec.rb`, `spec/system/dashboard_spec.rb`

**Interfaces:**
- Consumes: `Rsvp`, `Household#open_seats` (Task 6).
- Produces: `Headcount.new(wedding).for(event = nil) -> Headcount::Result` (a `Data` with `attending`, `pending`, `declined`, `open_seats`, `adults`, `children`, `infants`, `by_side` (`{bride:, groom:, both:}`), `meals` (hash by meal preference, attending adults and children only), `households_responded`, `households_partial`). Definitions are spec section 5.3: infants are excluded from `attending` plate counts and shown in `infants`; `open_seats` is never added to `attending`; "responded" means every named guest has a non-pending status for every invited event; `event = nil` aggregates across events by counting distinct guests.

- [ ] **Step 1: Write failing tests** using a fixture with 4 households: one fully answered, one partially answered (a guest added after answering), one with an infant, one with no guests. Assert exact numbers for each field, including: partial household counts under `households_partial` and not `households_responded`; "both" side is a separate bucket and no household appears in two; the empty household adds zero everywhere and raises nothing; pending is separate from attending and declined.
- [ ] **Step 2: Run** `bundle exec rspec spec/services/headcount_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** `Headcount` with grouped SQL queries, not per-row Ruby loops. Dashboard shows countdown, events, the result per event and the 10 most recent `RsvpChange` rows as recent activity.
- [ ] **Step 4: Run** `bundle exec rspec spec/services/headcount_spec.rb spec/system/dashboard_spec.rb`. Expected: PASS.
- [ ] **Step 5: Commit** `feat: headcount service and dashboard`

### Task 9: Guest list management, CSV import and export

**Files:**
- Create: `app/controllers/weddings/households_controller.rb`, `app/controllers/weddings/imports_controller.rb`, `app/controllers/weddings/exports_controller.rb`, `app/services/guests/csv_import.rb`, `app/services/guests/csv_export.rb`, `app/javascript/controllers/nested_guests_controller.js`, views, `spec/services/guests/csv_import_spec.rb`, `spec/services/guests/csv_export_spec.rb`, `spec/system/guest_list_spec.rb`

**Interfaces:**
- Consumes: `Household`, `Guest`, `EventInvitation`, `Rsvps::Sync` (Task 6), `Headcount` (Task 8).
- Produces: household form with nested guests (add/remove rows via Stimulus); new households are invited to all events by default; list filters via query params `side`, `status`, `event_id`, `meal`, `unshared`, `q` (name search); "paste a list" quick-add (`POST /weddings/:id/households/quick_add`, one household per blank-line group, one guest per line); `Guests::CsvImport.new(wedding, io).preview -> Result(rows:, errors:)` and `#commit -> Integer` (households created; commits nothing when any row errors); `Guests::CsvExport.call(wedding, households) -> String` (CSV with a meal count per event); a downloadable import template.

- [ ] **Step 1: Write failing tests:** import preview of a valid file lists rows and no errors; a row with an unknown `side` yields an error naming the line and `commit` creates nothing; a file with a UTF-8 byte-order mark and a Windows-1252 Excel export both import correctly; a Hindi name (`शर्मा परिवार`) and a 200-character name round-trip through import then export unchanged; quick-add of "Sharma family\nRaj\nSita\n\nVerma\nAmit" creates 2 households with 2 and 1 guests; filters narrow the list; the household form saves a per-household language (`locale`); another wedding's households, import and export return 404; deleting a household asks for confirmation (system spec) and removes its RSVP rows.
- [ ] **Step 2: Run** `bundle exec rspec spec/services/guests spec/system/guest_list_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** controllers and services. CSV parsing uses Ruby's `CSV` after detecting and stripping the BOM and transcoding to UTF-8.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: guest list, quick add, csv import and export`

### Task 10: Sharing links on WhatsApp

**Files:**
- Create: `app/services/phone_number.rb`, `app/services/whatsapp_link.rb`, `app/controllers/weddings/shares_controller.rb`, view partials, `spec/services/phone_number_spec.rb`, `spec/services/whatsapp_link_spec.rb`, `spec/requests/shares_spec.rb`
- Modify: `app/models/household.rb` (normalize `phone` before validation), `app/views/weddings/households/_row.html.erb`

**Interfaces:**
- Consumes: `Household#token`, `Wedding#whatsapp_template` (Task 3/6), `Household#regenerate_token!` (Task 7).
- Produces: `PhoneNumber.normalize(raw) -> String | nil` (E.164 using Phonelib, default country `IN`); `WhatsappLink.build(household:) -> String` (`https://wa.me/<digits>?text=<url-encoded message>`; the template supports `{household}`, `{wedding}`, `{link}`; the link is `/i/<token>` on `ENV["APP_HOST"]`; message language follows `household.locale`; with no phone it returns `https://wa.me/?text=...`); `POST .../households/:id/mark_shared` sets `link_shared_at`; `POST .../households/:id/regenerate_link`.

- [ ] **Step 1: Write failing tests:** `normalize` gives `"+919876543210"` for `"98765 43210"`, `"+91-98765-43210"` and `"09876543210"`, and nil for `"12"`; `build` contains `wa.me/919876543210`, the encoded household name and the token link; custom template placeholders are filled; mark_shared sets `link_shared_at` and the `unshared` filter then excludes it; regenerate_link changes the token and the old `/i/<old>` path no longer resolves (asserted in Task 12's spec too).
- [ ] **Step 2: Run** `bundle exec rspec spec/services/phone_number_spec.rb spec/services/whatsapp_link_spec.rb spec/requests/shares_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement.** Add a wedding settings field to edit `whatsapp_template` (with the three placeholders listed beside it and a default message in English and Hindi). A small Stimulus controller on the send button posts `mark_shared` then opens the WhatsApp link; a "Copy link" button uses the clipboard API.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: whatsapp sharing links and phone normalization`

### Task 11: Guest RSVP page

**Files:**
- Create: `app/controllers/guest/rsvps_controller.rb`, `app/views/guest/rsvps/*`, `app/services/guests/submit_rsvp.rb`, `spec/services/guests/submit_rsvp_spec.rb`, `spec/system/guest_rsvp_spec.rb`

**Interfaces:**
- Consumes: `Household` lookup by token, `Rsvps::Record` (Task 7), `Wedding#rsvp_open?` (Task 3).
- Produces: `GET /i/:token` and `PATCH /i/:token`; `Guests::SubmitRsvp.call(household:, answers:, new_guests:, source: :guest, actor: :guest_link, enforce_deadline: true) -> Result(ok:, errors:)` where `answers` is `{guest_id => {event_id => status, meal_preference:, dietary_notes:}}` and `new_guests` is a list of `{name:, age_group:}`; plus-ones are added only up to `household.open_seats` inside `household.with_lock` and get RSVP rows via `Rsvps::Sync` before their answers are recorded; the whole submit is one transaction and idempotent; after `Wedding#rsvp_open?` turns false the form is read-only; the page lists only events the household is invited to that have `visible_to_guests`.

- [ ] **Step 1: Write failing tests:** a household with 3 seats and 2 guests submitting 2 new people gets only 1 added and a visible message about the cap; two concurrent submissions at the cap (run in two threads) leave exactly the cap and no duplicate names; submitting the identical payload twice creates no duplicates and one change-log entry per real change; answering for an event the household is not invited to is ignored; after the deadline `PATCH` returns the read-only page and changes nothing; a household invited to no events and one with no guests each render a friendly "nothing to answer yet" message; hidden events never appear; system spec: on a 375px-wide viewport a guest answers every event and sees a confirmation summary.
- [ ] **Step 2: Run** `bundle exec rspec spec/services/guests/submit_rsvp_spec.rb spec/system/guest_rsvp_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** with plain forms (no heavy JavaScript) and Turbo for the confirmation. Keep page weight small: no external fonts besides the Devanagari subset.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: guest rsvp page with plus-ones and deadline`

### Task 12: Guest page protection, previews and privacy

**Files:**
- Create: `app/views/guest/rsvps/invalid.html.erb`, `app/views/guest/rsvps/_privacy.html.erb`, `config/initializers/rack_attack.rb`, `spec/requests/guest_security_spec.rb`
- Modify: `app/controllers/guest/rsvps_controller.rb`, `app/views/layouts/guest.html.erb`

**Interfaces:**
- Consumes: Task 11 controller, `Household#regenerate_token!` (Task 7).
- Produces: unknown, regenerated, discarded or deleted-wedding tokens all return the same neutral invalid page (404 status, no wedding details); every guest response sends `X-Robots-Tag: noindex` and `Referrer-Policy: no-referrer`; Open Graph tags carry wedding title, dates and cover image only; throttling of `/i/*` per IP (60/min) and per token (30/min) returning 429; a short privacy notice partial on the guest page.

- [ ] **Step 1: Write failing tests:** a garbage token and a regenerated old token return identical bodies and status; a household of a soft-deleted wedding returns the same body; headers are present; the OG tags never contain any guest or household name (assert with a household named "Secret Family"); the 61st request in a minute from one IP gets 429; the privacy notice text is present.
- [ ] **Step 2: Run** `bundle exec rspec spec/requests/guest_security_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** with `rack-attack` and a `before_action` that sets headers.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: guest link protection, previews and privacy notice`

### Task 13: Organizer-side RSVP entry and history

**Files:**
- Create: `app/controllers/weddings/rsvp_entries_controller.rb`, `app/views/weddings/households/_history.html.erb`, `spec/system/organizer_rsvp_spec.rb`

**Interfaces:**
- Consumes: `Guests::SubmitRsvp` with `source: :organizer, actor: current_user, enforce_deadline: false` (Task 11), `RsvpChange` (Task 7).
- Produces: `GET/PATCH /weddings/:id/households/:id/rsvp` reusing the guest form partial, saved with `source: :organizer` and the current user; organizers bypass the deadline; the household page shows the change log newest first (who, when, old to new).

- [ ] **Step 1: Write failing tests:** an organizer records an RSVP after the deadline and it is saved with `source: organizer`; the history shows both a guest-link change and an organizer change in order; an organizer of a different wedding gets 404.
- [ ] **Step 2: Run** `bundle exec rspec spec/system/organizer_rsvp_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** the controller and views; no change to the service is needed.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: organizers record rsvps and view history`

### Task 14: Hindi translations and language switching

**Files:**
- Modify: `config/locales/hi.yml`, `config/locales/*.yml`, `app/views/guest/rsvps/*`, `app/views/layouts/*`
- Create: `spec/system/locale_spec.rb`

**Interfaces:**
- Consumes: all guest-facing and organizer strings from earlier tasks (every view must already use `t(...)`, no literals).
- Produces: a complete `hi.yml` matching `en.yml` keys; a language toggle on the guest page that follows `household.locale` by default; the household's own locale used for the WhatsApp message.

- [ ] **Step 1: Write failing tests:** `bundle exec i18n-tasks missing` and `unused` report nothing; a household with `locale: "hi"` sees the Hindi page by default and the toggle switches to English; a Devanagari guest name renders in the Devanagari font (system spec asserts the computed `font-family` includes Noto Sans Devanagari).
- [ ] **Step 2: Run** `bundle exec i18n-tasks missing && bundle exec rspec spec/system/locale_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Fill in `hi.yml`** and mark it in the file header "needs native review by the owner before launch".
- [ ] **Step 4: Run the same commands.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: hindi translations and language toggle`

### Task 15: Wedding deletion, restore and export

**Files:**
- Create: `app/services/weddings/exporter.rb`, `app/jobs/export_wedding_job.rb`, `app/jobs/purge_wedding_job.rb`, `config/recurring.yml` entry, `spec/services/weddings/exporter_spec.rb`, `spec/jobs/purge_wedding_job_spec.rb`, `spec/requests/wedding_deletion_spec.rb`

**Interfaces:**
- Consumes: `Wedding#discarded_at`, all wedding-owned tables.
- Produces: `Wedding#soft_delete!`, `#restore!` (only within 14 days), `Wedding#purge_now!` (hard-deletes rows and Active Storage blobs); `Weddings::Exporter.call(wedding) -> Pathname` (zip of CSVs for events, households, guests, rsvps, a `wedding.json`, and the cover image); `ExportWeddingJob` emails an expiring download link; a recurring `PurgeWeddingJob` (daily) purges weddings discarded more than 14 days ago.

- [ ] **Step 1: Write failing tests:** owner soft-deletes and the wedding vanishes from lists and all guest links go invalid; restore within 14 days brings everything back; at day 15 the job removes rows and the attached blob; an organizer cannot delete or export; the zip contains the listed files and Hindi names intact.
- [ ] **Step 2: Run** `bundle exec rspec spec/services/weddings spec/jobs spec/requests/wedding_deletion_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** with `dependent: :destroy` chains and `ActiveStorage::Blob#purge`.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: wedding delete, restore, export and purge`

### Task 16: Deployment, storage, email and backups

**Files:**
- Create: `render.yaml`, `config/storage.yml` (R2 entry), `app/jobs/database_backup_job.rb`, `spec/jobs/database_backup_job_spec.rb`, `docs/deploy.md`
- Modify: `Dockerfile` (add `postgresql-client`), `config/environments/production.rb`, `config/recurring.yml`, `app/views/layouts/application.html.erb`

**Interfaces:**
- Produces: production Active Storage service `r2` (S3-compatible, config from `R2_*` env vars); SMTP delivery from `SMTP_*` env vars; `DatabaseBackupJob` (nightly `pg_dump` uploaded to R2 under `backups/`, keeping the last 14); an environment flag `DEMO_MODE=true` that shows a banner on organizer pages: "Demo deployment. Do not send real invitations."; `docs/deploy.md` listing every environment variable and the steps to move from the free tier to always-on hosting before the first real wedding.

- [ ] **Step 1: Write failing tests:** with `DEMO_MODE=true` the organizer layout shows the banner and with it unset it does not; `DatabaseBackupJob` calls `pg_dump` with the database URL and uploads one object (stub the shell call and the storage client); it deletes backups beyond the newest 14.
- [ ] **Step 2: Run** `bundle exec rspec spec/jobs/database_backup_job_spec.rb spec/system/demo_banner_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** the job, banner, `render.yaml` (web service plus Postgres on the free plan, `DEMO_MODE=true`) and the deploy notes.
- [ ] **Step 4: Run** the same command, then `docker build .`. Expected: tests PASS and the image builds.
- [ ] **Step 5: Commit** `feat: render deploy config, r2 storage, backups and demo banner`
