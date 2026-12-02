# Wedding Address, Maps Search and Couple Roles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A wedding-level address that new events start with, Google Maps place search on address fields, a confirmed cascade of address changes to events with a notice to coming families, and Bride and Groom roles.

**Architecture:** Two columns on `weddings` and one on `events` (with `map_url` dropped). One `Maps` helper builds the guest link. A `Weddings::AddressChange` service finds matching events and applies the change. `WeddingsController#update` renders a confirmation page when it has matches. A `VenueChangeNoticeJob` sends push and WhatsApp to coming families and writes their history. A Stimulus `place-search` controller wraps Google's `PlaceAutocompleteElement` and falls back to a plain field. Roles are two more strings in `Membership::ROLES`.

**Tech Stack:** Rails 8.1, Ruby 4.0, PostgreSQL 17, Hotwire/Stimulus via importmap, Tailwind v4 (Noir Aurora), RSpec + FactoryBot, Solid Queue.

**Spec:** docs/superpowers/specs/2026-12-02-wedding-address-maps-couple-roles-design.md

## Global Constraints

- All new user-facing text exists in `config/locales/en.yml` and `config/locales/hi.yml`; `bundle exec i18n-tasks missing` and `unused` stay clean. Never run `i18n-tasks normalize`.
- CI must stay green: `bundle exec rspec`, `bin/rubocop`, `bin/brakeman -q --no-pager`, `bin/importmap audit`, `bin/rails tailwindcss:build`.
- Commit messages are one line, conventional prefix (`feat:`, `fix:`, `docs:`), never mention Claude, no trailers.
- Address comparison: `address.to_s.squish`. A blank old wedding address never matches events.
- Matching events: same wedding, `starts_at > Time.current`, hidden ones included, `address.squish == old_address.squish`.
- Notice audience: `Household.kept`, same wedding, `response: "attending"`; sent only when at least one updated event has `visible_to_guests: true`.
- WhatsApp template name: `config.x.whatsapp_venue_change_template = ENV["WHATSAPP_VENUE_CHANGE_TEMPLATE"].presence || "venue_changed"`; params `[wedding.title, new_address, wedding.invite_url]`.
- WhatsApp phone: `household.main_contact&.phone.presence || household.phone.presence`, only when `household.whatsapp_reminders`.
- History: `RsvpChange` kind `venue_changed`, `actor_label: RsvpChange.actor_label(user)`, `new_value: new_address`.
- Maps link: `https://www.google.com/maps/search/?api=1&query=<url-encoded address>` plus `&query_place_id=<place_id>` when present.
- Google key: `ENV["GOOGLE_MAPS_BROWSER_KEY"]` as `config.x.google_maps_browser_key`; the Maps script loads only on the wedding and event forms and only when the key is set.
- Roles: `Membership::ROLES = %w[owner organizer bride groom]`. Owner-only stays owner-only. Labels: Bride / दुल्हन, Groom / दूल्हा.
- Never log full phone numbers.

## Review Focus

1. An organizer edits the wedding without touching the address → it saves directly, with no confirmation page and no notice.
2. A wedding gets its first address while events have blank addresses → no confirmation, and no event is changed.
3. The confirmation form is submitted twice (double click, or back then resubmit) → the second submit finds no matches, so no second notice goes out.
4. An event that has already started keeps its old address even when it matches.
5. A cover image chosen on the form survives the confirmation page.

---

### Task 1: Address columns, maps link, and map_url removal

**Files:**
- Create: `db/migrate/20261202100001_add_address_to_weddings_and_place_to_events.rb`
- Create: `app/services/maps.rb`
- Modify: `app/models/event.rb`, `app/helpers/application_helper.rb` (remove `safe_map_url`), `app/views/guest/shared/_event.html.erb`, `app/views/weddings/events/_form.html.erb` (drop the map_url field), `app/controllers/weddings/events_controller.rb` (params), `app/services/weddings/exporter.rb`, `config/locales/en.yml`, `config/locales/hi.yml`
- Test: `spec/services/maps_spec.rb`, `spec/models/event_spec.rb`, `spec/requests/guest_security_spec.rb`, `spec/requests/guest_rsvps_spec.rb`, `spec/services/weddings/exporter_spec.rb`

**Interfaces:**
- Produces: `weddings.address` (text), `weddings.place_id` (string), `events.place_id` (string); `events.map_url` gone.
- Produces: `Maps.url(address:, place_id: nil) -> String | nil` (nil when the address is blank).

- [ ] **Step 1: Write failing tests**

```ruby
# spec/services/maps_spec.rb
RSpec.describe Maps do
  it "builds a search link with the place" do
    expect(Maps.url(address: "Taj Falaknuma, Hyderabad", place_id: "ChIJ123"))
      .to eq("https://www.google.com/maps/search/?api=1&query=Taj%20Falaknuma%2C%20Hyderabad&query_place_id=ChIJ123")
  end
  it "leaves the place out when there is none" do
    expect(Maps.url(address: "Udaipur", place_id: "")).to eq("https://www.google.com/maps/search/?api=1&query=Udaipur")
  end
  it "is nil without an address" do
    expect(Maps.url(address: "  ", place_id: "ChIJ123")).to be_nil
  end
end
```

Guest page (in `spec/requests/guest_rsvps_spec.rb`, replacing the map_url setup): an event with `address: "Rose Garden, Jaipur", place_id: "ChIJabc"` renders a link whose href equals `Maps.url(address: "Rose Garden, Jaipur", place_id: "ChIJabc")`, with `rel="noopener noreferrer"`; an event with a blank address renders no map link. Remove the `map_url` examples from `event_spec.rb` and the `#safe_map_url` block from `guest_security_spec.rb`. Exporter: `events.csv` has a `place_id` header and no `map_url`; `wedding.json` includes `"address"` and `"place_id"`.

- [ ] **Step 2: Run the tests and see them fail**

Run: `bundle exec rspec spec/services/maps_spec.rb spec/requests/guest_rsvps_spec.rb spec/services/weddings/exporter_spec.rb`
Expected: FAIL (`uninitialized constant Maps`, missing columns)

- [ ] **Step 3: Migration, `Maps.url`, and removal of map_url**

Migration: `add_column :weddings, :address, :text`, `add_column :weddings, :place_id, :string`, `add_column :events, :place_id, :string`, `remove_column :events, :map_url, :string`. `Maps.url` uses `ERB::Util.url_encode`. Remove the map_url validation, field, param, helper and locale keys. The guest button calls `Maps.url(address: event.address, place_id: event.place_id)`. Add `place_id` to the event params and the exporter columns, and `address place_id` to `wedding_json`.

- [ ] **Step 4: Run the tests and see them pass**

Run: `bin/rails db:migrate && bundle exec rspec`
Expected: all pass

- [ ] **Step 5: Commit**

`git commit -m "feat: wedding address columns and maps link built from the place"`

---

### Task 2: Wedding address field, event prefill, Venue needed badge

**Files:**
- Modify: `app/views/weddings/_form.html.erb`, `app/controllers/weddings_controller.rb` (`wedding_params` gains `address place_id`), `app/controllers/weddings/events_controller.rb#new`, `app/views/weddings/events/_form.html.erb` (hidden `place_id`), `app/views/weddings/events/index.html.erb`, `app/views/weddings/show.html.erb` (show the address under the dates when present), locales
- Test: `spec/requests/wedding_settings_spec.rb`, `spec/requests/events_spec.rb`

**Interfaces:**
- Consumes: the Task 1 columns.
- Produces: wedding form fields `wedding[address]` (text area) and `wedding[place_id]` (hidden); event form fields `event[address]` and `event[place_id]` (hidden). Task 3 wraps both pairs in the same markup: a wrapper `div` with `data-controller="place-search"`, the text field with `data-place-search-target="address"`, and the hidden field with `data-place-search-target="placeId"`.

- [ ] **Step 1: Write failing tests**

- `POST wedding_path` with `address: "Rambagh Palace, Jaipur", place_id: "ChIJr"` saves both. A wedding with an address shows it on its page.
- `GET new_wedding_event_path` for a wedding with `address: "Rambagh Palace, Jaipur", place_id: "ChIJr"` renders `event[address]` with that value and `event[place_id]` with `ChIJr`, and an empty `event[venue_name]`.
- On the events list, an event with a blank `venue_name` shows "Venue needed" and one with a venue doesn't.

- [ ] **Step 2: Run the tests and see them fail**

Run: `bundle exec rspec spec/requests/events_spec.rb spec/requests/wedding_settings_spec.rb`
Expected: FAIL

- [ ] **Step 3: Implement**

`EventsController#new` builds `Current.wedding.events.build(address: Current.wedding.address, place_id: Current.wedding.place_id)`. Wedding form hint text: "Where the wedding takes place. New events start with this address." / Hindi equivalent. Badge key `weddings.events.index.venue_needed`: "Venue needed" / "स्थल का नाम जोड़ें".

- [ ] **Step 4: Run the tests and see them pass**

Run: `bundle exec rspec spec/requests/events_spec.rb spec/requests/wedding_settings_spec.rb`
Expected: PASS

- [ ] **Step 5: Commit**

`git commit -m "feat: wedding address prefills new events, and events without a venue are flagged"`

---

### Task 3: Google Maps place search

**Files:**
- Create: `app/javascript/controllers/place_search_controller.js`, `app/views/shared/_google_maps_script.html.erb`
- Modify: `config/environments/{development,test,production}.rb` (`config.x.google_maps_browser_key = ENV["GOOGLE_MAPS_BROWSER_KEY"].presence`), `app/views/weddings/_form.html.erb`, `app/views/weddings/events/_form.html.erb`, `app/views/layouts/application.html.erb` (`yield :head` is already there)
- Test: `spec/requests/wedding_settings_spec.rb`, `spec/requests/events_spec.rb`

**Interfaces:**
- Consumes: the Task 2 markup (`place-search` wrapper with `address` and `placeId` targets).
- Produces: nothing used by later tasks.

- [ ] **Step 1: Write failing tests**

- With `Rails.configuration.x.google_maps_browser_key = "test-key"` (restore it after), `GET edit_wedding_path` and `GET new_wedding_event_path` include a script tag with `src` starting `https://maps.googleapis.com/maps/api/js?key=test-key` and `libraries=places`, `loading=async`.
- With the key nil, neither page includes `maps.googleapis.com`, and the address field is still a plain text area.

- [ ] **Step 2: Run the tests and see them fail**

Run: `bundle exec rspec spec/requests/events_spec.rb spec/requests/wedding_settings_spec.rb`
Expected: FAIL

- [ ] **Step 3: Implement**

The partial renders the script into `content_for :head` only when the key is present, with `async` and `callback=placeSearchReady`. The callback dispatches a `place-search:ready` event on `window`. The Stimulus controller waits for `google.maps.importLibrary("places")`, then inserts a `PlaceAutocompleteElement` (restricted to no type; `includedRegionCodes` unset) above the text field. On `gmp-select` it calls `place.fetchFields({ fields: ["formattedAddress", "displayName"] })`, then sets the address target to `"<displayName>, <formattedAddress>"` (just `formattedAddress` when it already starts with the display name) and the placeId target to `place.id`. An `input` event on the address target clears the placeId target. If the library never loads, the controller does nothing, so the plain field still works. Respect both themes: style the element with `color-scheme` and the `--vd-*` tokens.

- [ ] **Step 4: Run the tests and see them pass, then check in the browser**

Run: `bundle exec rspec spec/requests/events_spec.rb spec/requests/wedding_settings_spec.rb`
Expected: PASS. In dev without a key, the forms show a plain address field and nothing errors in the console.

- [ ] **Step 5: Commit**

`git commit -m "feat: Google Maps place search on wedding and event addresses"`

---

### Task 4: Confirming a wedding address change

**Files:**
- Create: `app/services/weddings/address_change.rb`, `app/views/weddings/confirm_address.html.erb`
- Modify: `app/controllers/weddings_controller.rb#update`, locales
- Test: `spec/services/weddings/address_change_spec.rb`, `spec/requests/wedding_address_change_spec.rb`

**Interfaces:**
- Consumes: the Task 1 columns.
- Produces: `Weddings::AddressChange.new(wedding)` where `wedding` has unsaved attribute changes:
  - `#matching_events -> Array<Event>`: empty unless `address` changed, compared after `squish`, and the old address isn't blank.
  - `#apply!(user) -> Array<Event>`: one transaction. It saves the wedding, then each matching event gets `address`, `place_id` and `venue_name: nil`. It returns the updated events, and after commit enqueues `VenueChangeNoticeJob.perform_later(wedding.id, event_ids, user.id)` when at least one is visible. Raises `ActiveRecord::RecordInvalid` if the wedding is invalid.
- Produces: `params[:apply_to_events]` of `"yes"` or `"no"` on `PATCH wedding_path`.

- [ ] **Step 1: Write failing tests**

Service (`travel_to Time.zone.local(2026, 12, 2)`, wedding address "Old Fort, Jaipur"):
- Events at "Old Fort, Jaipur" and " Old  Fort, Jaipur " in the future match. An event at "Hotel Clarks" doesn't. A past event at "Old Fort, Jaipur" doesn't. A hidden future event at "Old Fort, Jaipur" does.
- Changing only the title → `matching_events` is empty.
- An old address of nil or "" → `matching_events` is empty, even with events whose address is blank.
- `apply!` sets the new address and place_id, clears `venue_name` on matching events only, and returns them.
- `apply!` enqueues `VenueChangeNoticeJob` with `(wedding.id, matching_ids, user.id)` when one matching event is visible, and doesn't when all are hidden. (Task 5 defines the job; for this task, stub the job class in the spec with `stub_const("VenueChangeNoticeJob", Class.new(ApplicationJob) { def perform(*) = nil })`.)

Request:
- `PATCH` with only the address changed and matching events → 200, renders the confirmation listing the event names, and the wedding is unchanged in the database.
- Resubmitting with `apply_to_events: "yes"` → redirect to `wedding_events_path` with a flash naming the events and saying their venue names are empty; events updated.
- With `apply_to_events: "no"` → the wedding is updated, events are unchanged, nothing is enqueued, and it redirects to `wedding_path`.
- An address change with no matching events → saves directly.
- An invalid form (blank title) with an address change → 422 with the form, not the confirmation page.
- A cover image uploaded with the first submit appears on the wedding after `apply_to_events: "yes"`. The confirmation page carries `wedding[cover_image]` as a signed blob id.
- Review Focus 3: submitting `"yes"` twice enqueues the job once (the second submit has no matches, so it saves directly).

- [ ] **Step 2: Run the tests and see them fail**

Run: `bundle exec rspec spec/services/weddings/address_change_spec.rb spec/requests/wedding_address_change_spec.rb`
Expected: FAIL

- [ ] **Step 3: Implement**

`update`: `@wedding.assign_attributes(wedding_params(...))`. If it's invalid, render `:edit` 422. Build `change = Weddings::AddressChange.new(@wedding)`. With no matches or `apply_to_events == "no"`, save and redirect as today. With `"yes"`, call `change.apply!(Current.user)` and redirect to the events list with the flash. Otherwise, if a new cover image was attached, `ActiveStorage::Blob.create_and_upload!` it and keep its `signed_id`, then render `:confirm_address` (200). That page has hidden fields for every permitted wedding param, the cover image's signed id, and two submit buttons named `apply_to_events` with values `yes` and `no`, plus a Back link to `edit_wedding_path`. Flash text: "Updated the address on %{events}. Their venue names are now empty; please add them." in English and Hindi.

- [ ] **Step 4: Run the tests and see them pass**

Run: `bundle exec rspec`
Expected: all pass

- [ ] **Step 5: Commit**

`git commit -m "feat: ask before moving events to a new wedding address"`

---

### Task 5: Telling coming families about the new address

**Files:**
- Create: `app/jobs/venue_change_notice_job.rb`
- Modify: `app/models/rsvp_change.rb` (add `venue_changed` to `KINDS`), `config/environments/{development,test,production}.rb` (`whatsapp_venue_change_template`), locales (`venue_change.push_title`, `venue_change.message`), the household history view if it maps kinds to labels
- Test: `spec/jobs/venue_change_notice_job_spec.rb`

**Interfaces:**
- Consumes: `VenueChangeNoticeJob.perform_later(wedding_id, event_ids, user_id)` from Task 4, `Push::Sender.deliver(subscription, title:, body:, url:)`, and `Rails.configuration.x.whatsapp_provider`.
- Produces: `VenueChangeNoticeJob#perform(wedding_id, event_ids, user_id)`.

- [ ] **Step 1: Write failing tests**

With a provider double that records `send_template` calls (set `Rails.configuration.x.whatsapp_provider` to its class name):
- An attending household with a main contact phone and `whatsapp_reminders: true` gets one `send_template(to: phone, template: "venue_changed", params: [title, wedding.address, wedding.invite_url], locale: household.locale)`.
- Pending, declined and discarded households get nothing.
- A household with `whatsapp_reminders: false` gets no WhatsApp message, but still gets push.
- An attending household with a push subscription gets `Push::Sender.deliver` with the title "Venue changed" in its language and a body containing the new address. Stub `Push.enabled?` to true.
- Each notified household gets one `RsvpChange` of kind `venue_changed` with `new_value: wedding.address` and the user's actor label.
- A provider that raises for one household still lets the next household be notified. The log doesn't contain the phone number.
- A deleted wedding or a missing user → it does nothing.

- [ ] **Step 2: Run the tests and see them fail**

Run: `bundle exec rspec spec/jobs/venue_change_notice_job_spec.rb`
Expected: FAIL

- [ ] **Step 3: Implement**

Message text (`venue_change.message`): "The venue address for %{wedding} has changed to %{address}. See the details: %{link}", with a Hindi equivalent. Use `I18n.with_locale(household locale, falling back to "en")`.

- [ ] **Step 4: Run the tests and see them pass**

Run: `bundle exec rspec`
Expected: all pass

- [ ] **Step 5: Commit**

`git commit -m "feat: tell coming families when the wedding venue address changes"`

---

### Task 6: Bride and groom roles

**Files:**
- Modify: `app/models/membership.rb`, `app/views/weddings/members/index.html.erb` (a role select instead of the toggle), `app/controllers/weddings/members_controller.rb` (unchanged guard; keep `Membership::ROLES.include?`), locales (`weddings.roles.bride`, `weddings.roles.groom`, and the select's label and Save button; remove the `make_owner` and `make_organizer` keys if they're no longer used)
- Test: `spec/requests/members_spec.rb`, `spec/models/membership_spec.rb` (create it if missing)

**Interfaces:**
- Produces: `Membership::ROLES == %w[owner organizer bride groom]`.

- [ ] **Step 1: Write failing tests**

- `MemberInvite` and `Membership` accept `bride` and `groom` and reject `"aunt"`.
- An owner sets a member to `groom` → saved, and the members page shows "Groom".
- A bride member can open the guest list, edit an event and edit the wedding. They get 403 on export, delete, and changing roles, the same as an organizer.
- The last owner can't change themselves to `bride` (the alert `weddings.members.last_owner`).
- An invite with role `bride`, once accepted, creates a `bride` membership.

- [ ] **Step 2: Run the tests and see them fail**

Run: `bundle exec rspec spec/requests/members_spec.rb spec/models/membership_spec.rb`
Expected: FAIL

- [ ] **Step 3: Implement**

The members page has a per-member `form_with` containing a role `select` from `Membership::ROLES` and a Save button. It's shown to owners only, as the toggle is today.

- [ ] **Step 4: Run the full CI set**

Run: `bundle exec rspec && bin/rubocop && bin/brakeman -q --no-pager && bundle exec i18n-tasks missing && bundle exec i18n-tasks unused && bin/importmap audit && bin/rails tailwindcss:build`
Expected: all clean

- [ ] **Step 5: Commit**

`git commit -m "feat: bride and groom roles with organizer access"`
