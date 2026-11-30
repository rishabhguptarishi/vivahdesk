# Wedding Manager: Indian RSVP, Family & Travel, Menus, Event Reminders, Ask

Status: draft for approval. Date: 2026-11-30.
Supersedes the RSVP parts of `2026-11-29-foundation-guests-rsvp-design.md` (sections 5.3–5.5). Everything else in that design stays.
Items marked **(Call)** are my decisions, not the owner's; they are listed at the end.

## 1. Why this change

The first build modelled RSVP the Western way: each person answers each event, picks a meal, and a household has a seat cap. The owner corrected this. At Indian weddings relatives attend every event, so:

- A guest answers **once for the whole wedding**: coming or not.
- The guest adds **the family members coming with them**, with no limit; organizers review the list later.
- The guest gives **arrival and departure** (date, approximate time) and **how they travel**, so organizers can plan pickups and rooms. Some family members may travel separately.
- **Meals are menus the organizer publishes per event**, not choices guests make.
- Guests get a **notification when an event is about to start**, through browser notifications and WhatsApp.
- Everyone gets an **Ask** button: a plain-language question box answered from the wedding's data.

## 2. Goals, non-goals, anti-goals

**Goals**
1. A guest responds for their whole family, with travel, in under two minutes on a phone, from the personal link.
2. Organizers see an accurate headcount of people coming (adults, children, infants, by side) and an arrivals list by date and time.
3. Organizers publish a menu per event; guests see it on their page.
4. Guests who opted in get an event-start reminder by browser notification, and every responding household with a phone gets one by WhatsApp once a WhatsApp provider is configured.
5. Organizers can ask questions about their wedding's data in plain English or Hindi and get correct answers; guests can ask about their own family and the wedding's events, menus and venues.

**Non-goals (this design)**
- QR check-in, vendor ledger and payments, room allocation. Ask will answer questions about these only after those pieces exist.
- What guests may learn about **other** households through Ask. **Decision pending with the owner** (options were: own family only, rooms/check-in of anyone, or nothing). Until decided, guests get only their own household's data.
- Choosing and contracting a WhatsApp provider. The app ships with a provider interface and a log-only driver; a real provider is plugged in when the owner has an account and approved templates.

**Anti-goals**
- Ask revealing anything to a guest about another household, or anything about money, phones or travel of others, however the question is phrased.
- Ask inventing answers. If the data doesn't hold the answer, it says so.
- Reminders sent to people who declined, or sent twice for the same event.
- Losing answers guests already gave under the old model (no real data exists yet, so a clean migration is acceptable).

## 3. Constraints

- Everything in the first design's constraints still holds (Rails 8.1, Hotwire, Postgres, Solid Queue/Cache/Cable, no Redis, en + hi strings, RSpec, CI, free infrastructure during pilot).
- The LLM is Claude via the official `anthropic` Ruby gem, model `claude-opus-5-5`, API key from `ANTHROPIC_API_KEY`. Ask is disabled (button hidden) when no key is configured.
- Browser push uses the Web Push standard with VAPID keys from env (`VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`), via the `web-push` gem.
- WhatsApp sending goes through a provider interface; credentials from env. With no provider configured, messages are logged, not sent.

## 4. Approaches considered

**Reworking the existing code** (decided in conversation): rework on the current, unmerged branch rather than hiding the per-event engine behind one answer or merging the wrong design first.

**Ask** (my analysis):
1. Let Claude write SQL. Rejected: tenancy and privacy would depend on the model behaving.
2. **Chosen: Claude with a small set of read-only lookup tools, each already scoped to the asker's wedding and role.** A guest's tool set simply doesn't contain organizer lookups, so no phrasing can reach them.
3. Fixed menu of canned questions. Rejected: the owner wants free-form questions.

**Reminders** (decided in conversation): both browser push (free) and WhatsApp (paid, reliable).

## 5. The design

### 5.1 Data model changes

- **Household response.** `households` gains `response` (`pending` | `attending` | `declined`, default pending), `responded_at`, `dietary_note` (free text, optional, max 500). **(Call)**
- **Removed:** per-event `rsvps`, `event_invitations`, household `seats_allowed`, guest `meal_preference` and `dietary_notes`. All households are invited to the whole wedding. Events keep `visible_to_guests` so organizers can draft events privately. **(Call)**
- **Family members** stay in the `guests` table: `name`, `age_group` (adult | child | infant), `relation` (optional free text, max 50), `phone` (optional, normalized E.164), `added_by_guest` (boolean), `reviewed_at` (nullable). Organizer-added members are reviewed automatically. Guest-added members show a "New" badge until an organizer marks them reviewed. The first guest of a household is the main contact. **(Call)**
- **Travel.** New `travel_plans` table: `household_id`, `guest_id` (null = the family's plan), `arrival_at`, `departure_at` (timestamps, entered and shown in the wedding's time zone), `transport_mode` (own_car | train | flight | bus | other), `transport_number` (optional), `station` (optional: station or airport), `needs_parking` (boolean). One family plan per household; a member who ticks "travelling separately" gets their own row. Arrival is required when the household says attending; departure optional; departure must not be before arrival. **(Call)**
- **Menus.** New `menu_items` table: `event_id`, `course` (starters | mains | breads | rice | desserts | drinks | live_counter | other), `name`, `diet` (veg | non_veg | jain | vegan), `position`. **(Call)**
- **Change log.** `rsvp_changes` keeps its append-only rules; kinds become `response` (old → new), `member_added`, `member_removed`, `travel_changed`, `token_regenerated`.
- **Push subscriptions.** New `push_subscriptions` table: `household_id`, `endpoint` (unique), `p256dh`, `auth`, `locale`, timestamps. Deleted when the push service reports it gone.
- **Reminders.** New `event_reminders` table: `event_id`, `channel` (push | whatsapp), `household_id`, `sent_at`, unique on (event, channel, household) so nothing is sent twice.
- **Ask log.** New `ask_questions` table: `wedding_id`, asker (user or household), `question`, `answer`, `tools_used`, token counts, timestamps. Visible to owners for review; purged with the wedding.

### 5.2 Guest page (`/i/:token`)

Same link, protections and languages as before. The page now shows, top to bottom:
1. Wedding title, cover, all visible events with date, time, venue, dress code, and **each event's menu** grouped by course with diet tags.
2. **"Will you attend?"** Coming / Not coming.
3. If coming: **family members** list. The main contact is pre-filled; "Add a person" adds rows (name, age group, relation, phone for adults), with no limit. Guests can remove members they added; organizer-added members can be edited but not removed by guests. **(Call)**
4. **Travel**: arrival date and time, departure date and time, transport mode, number, station or airport, needs parking. Next to each member, "travelling separately" opens that member's own travel fields.
5. Optional dietary note for the family.
6. **"Remind me when events start"**: a button that asks for browser notification permission and saves the subscription.
7. Save. Answers can be changed until the RSVP deadline; after it the page is read-only, as before.

The whole save is one transaction under a household lock, as before. Same-name members within a household are not duplicated.

### 5.3 Organizer side

- **Guest list**: shows response, number of people coming, arrival date, and a "New" badge for unreviewed guest-added members; filter by response, side, arrival date, "has new members". Organizers can record or change a household's response, members and travel for phone-call RSVPs (same form, never locked out).
- **Headcount** (dashboard): households responded / pending / declined; people coming (adults, children, infants) total and by side; people arriving per day.
- **Arrivals** page: a list by date and time of who arrives (family or member), how, train/flight number, station, people count, parking. Departures likewise. CSV export.
- **Menus**: on each event's page, add, edit, reorder and delete menu items.
- **CSV import/export**: columns change to `household, guest, relation, side, phone, age_group` (events, meal and status columns removed). **(Call)**

### 5.4 Event reminders

- Each event has `remind_minutes_before` (default 30, organizer-editable, 0 = no reminder). **(Call)**
- A recurring Solid Queue job every 5 minutes finds visible events whose reminder time has passed and whose start is still in the future, and sends to every **attending** household: a push to each of its subscriptions and a WhatsApp message to the main contact's phone. Each (event, channel, household) is recorded in `event_reminders` before sending, so a crash or rerun never double-sends. **(Call)**
- Message text, in the household's language: "<Event> starts at <time> at <venue>." with the guest link.
- WhatsApp: `Whatsapp::Provider` interface with `send_template(to:, template:, params:, locale:)`. Drivers: `LogOnly` (default) and one real provider chosen when the owner signs up (out of scope). Template names come from config.
- Push: VAPID-signed Web Push; a small service worker (`/service-worker.js`) shows the notification and opens the guest link on tap. iPhone support needs the page added to the home screen; the guest page explains this in one line.

### 5.5 Ask

- A button on organizer pages and on the guest page opens a small question box. Answers stream in, in the asker's language.
- Server side: one Claude request loop (`claude-opus-5-5`, adaptive thinking, low or medium effort) with read-only tools. The system prompt states the wedding, today's date in the wedding's time zone, the asker's role, and "answer only from tool results; say you don't know otherwise; never reveal data the tools don't return."
- **Organizer tools** (all scoped to `Current.wedding`): find households/guests by name; a household's response, members and travel; headcount; arrivals and departures for a date range; events with times and menus; recent changes. Later pieces add tools for check-in, payments and rooms.
- **Guest tools** (scoped to their own household): own response, members and travel; events, times, venues and menus. Nothing about other households until the pending decision is made.
- Limits: per asker 20 questions per hour (rate-limited like the guest link), max 3 tool rounds per question, question max 500 characters. Errors and refusals show a polite fallback. Every question and answer is logged in `ask_questions`.
- Ask is off when `ANTHROPIC_API_KEY` is absent.

### 5.5a Add to calendar

- On the guest page, each visible event has an **"Add to Google Calendar"** link: `https://calendar.google.com/calendar/render?action=TEMPLATE` with `text` (event name, wedding title), `dates` (UTC start/end; end defaults to start + 3 hours when missing), `ctz` (wedding time zone), `location` (venue + address) and `details` (dress code and wedding title). No Google API or account setup. **(Call)**
- An **"Add all events (.ics)"** download (`GET /i/:token/calendar.ics`, RFC 5545, one VEVENT per visible event, stable UIDs per event so re-imports update rather than duplicate where calendars support it) for Apple Calendar, Outlook and Google. **(Call)**
- Neither includes the household's private link or any guest data. **(Call)**
- Entries already added don't update when an organizer changes an event; a subscribable calendar feed is a possible later addition.

### 5.6 Security and privacy

- Tools are the only data path; each one re-applies the wedding (and household, for guests) scope in its own query.
- Guest Ask runs on the guest link's household, never on IDs supplied in the question.
- Push endpoints and phone numbers are never shown to guests.
- The data export (piece 15) adds travel plans, menus, push subscriptions (endpoints only, no keys), reminders and Ask log; purge deletes them.

## 6. Migration of the existing build

No real wedding data exists yet. Migrations drop `rsvps` and `event_invitations` and the removed columns, and add the new tables and columns. The services, views, specs and the headcount built on per-event RSVPs are rewritten; the household lock, idempotency, link protections, Hindi, deletion/export and deployment work carry over.

## 7. Build order

1. Data model migration + guest page rework (response, members, travel) + organizer record form + change log.
2. Headcount, arrivals/departures page, guest list columns and filters, CSV import/export update.
3. Event menus (organizer editing, guest display) and add-to-calendar (Google link per event, .ics for all events).
4. Event reminders: push (subscriptions, service worker, sender), WhatsApp interface with log-only driver, scheduler job.
5. Ask: organizer tools and guest tools, UI, logging, limits.
6. Export/purge updates for the new tables; deploy docs (VAPID, Anthropic, WhatsApp env vars).

## 8. Left to the builder

Visual layout, exact column types and indexes, Stimulus details for adding member rows and the travelling-separately toggle, service-worker code, Ask UI styling, tool names and JSON schemas, prompt wording beyond section 5.5, CSV column order.

## 9. Calls made by me (for the owner to check)

1. Dietary needs become one optional note per family, not per person.
2. Per-event invitations are removed; every household is invited to every event. Hidden events stay for organizer drafts.
3. Family members keep the existing `guests` table, adding relation and a "New until reviewed" marker.
4. Travel is a family plan plus optional per-member plans; arrival required when attending, departure optional.
5. Menu items have a course and a diet tag; no prices.
6. Guests can remove only members they added themselves.
7. CSV import/export drops event, meal and status columns and adds relation.
8. Reminders default to 30 minutes before each event, go only to attending households, and are deduplicated per event, channel and household.
9. Ask uses Claude Opus 5.5 with read-only, role-scoped tools; 20 questions per hour per asker; every question is logged for owners.
10. Until the owner decides, guests' Ask sees only their own household.

## 10. Settled after the builder check (all my calls)

11. **Main contact** is a stored `main_contact` boolean on `guests`, exactly one per household (set to the first member on create; organizers can change it; guests can't remove the main contact). WhatsApp reminders go to the main contact's phone, falling back to `households.phone`; with neither, WhatsApp is skipped for that household.
12. **Declining or going back to pending** keeps members and travel. Headcount, arrivals/departures, reminders and Ask's headcount/arrivals tools count **attending households only**. No cascaded deletes.
13. **Ask access**: owners and organizers both get Ask (same tools; money tools arrive with the vendor piece). Owners get a simple "Ask log" page (step 5). `ask_questions` is personal data: included in the wedding export and deleted by purge.
14. **Guest Ask scope**: only events visible to guests and their menus; the household's own members, phones and travel are included.
15. **Migration**: drop `rsvps`, `event_invitations`, `seats_allowed`, `meal_preference`, `dietary_notes` with no backfill; existing households get `response = pending`; the first guest of each becomes main contact. Development databases may be reset.
16. **Travel times**: the form asks for a **date (required when attending) and an optional time**. Stored as `arrival_on` (date) + `arrival_time` (time, nullable), and likewise for departure, in the wedding's time zone. Arrivals sort by date, then time, unknown times last. Departure date must not be before arrival date.
17. **Ask rate limit**: 20 per hour counted per asker (user id or household id) in Rails.cache (Solid Cache), not per IP.
18. **Reminders**: never re-sent for the same event, channel and household, even if the event is edited afterwards. Households who say "attending" after the reminder time get none. Events whose start has passed are skipped.
19. **WhatsApp consent**: reminders go to attending households only. The guest form has a "Send me event reminders on WhatsApp" checkbox, checked by default, stored as `households.whatsapp_reminders`; unticking opts out.
20. **Push subscriptions**: one row per device endpoint; deleted when the household is discarded, when the push service reports the endpoint gone, and when the household link is regenerated (devices subscribed through the old link are revoked).
21. **CSV import**: imported households start `pending`; imported members are organizer-added (already reviewed); each household's first row is the main contact; an existing household name is still an error; unknown extra columns (for example old `events`/`meal`) are ignored.
23. **Add to calendar**: a Google Calendar link per event plus one .ics file with all visible events; no private link or guest data in calendar entries; no live-updating feed for now.
22. **Claude SDK**: the builder verifies the `anthropic` gem's current API before writing code (thinking is always on for this model, so no thinking parameter is needed). Answers stream to the page with Turbo Streams over Solid Cable from a background job.
