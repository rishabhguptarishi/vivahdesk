# Guest Phone Login Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace per-family secret links with one public invite link per wedding, where guests log in with a WhatsApp/SMS one-time code (MSG91) and manage only the family whose login numbers include theirs.

**Architecture:** A wedding gets an `invite_token` and a public page at `/w/:invite_token`. Phone codes (`PhoneLoginCode`) mirror the organizer `LoginCode`; codes go out through an `Otp::Sender` (MSG91 in production, a log sender in dev/test). A verified number that is on a family gets a `GuestSession` (signed per-wedding cookie); the existing `Guest::*` controllers resolve the household from that session instead of `:token`. Unknown verified numbers get a 30-minute encrypted cookie that allows a name lookup and a `GuestRequest`, which organizers approve or decline.

**Tech Stack:** Rails 8.1, Ruby 4.0, PostgreSQL 17, Hotwire/Stimulus (importmap), Tailwind v4 (tailwindcss-rails), RSpec + FactoryBot, Rack::Attack, Phonelib, Net::HTTP. No new gems.

**Spec:** `docs/superpowers/specs/2026-12-01-guest-phone-login-design.md`

## Global Constraints

- No new gems. Outbound HTTP uses `Net::HTTP` with `open_timeout: 5, read_timeout: 5` (as `Push::Sender` does).
- Phone codes: 6 digits, 10 minutes, single use, 5 wrong tries per code, 3 codes per number per 10 minutes, any of the 3 newest live codes accepted, stored only as a salted SHA256 digest.
- Code sending per IP: 10 an hour per wedding link.
- A code is always "sent" whether or not the number is on a family; the page never reveals whether a number is invited before the code is verified.
- Default channel WhatsApp; code screen offers "Send by SMS instead".
- Guest session: lasts 90 days from last use; signed, httponly, SameSite=Lax cookie named `vd_guest_<wedding_id>`; re-checked on every request.
- Verified-but-no-family cookie: encrypted, httponly, SameSite=Lax, `vd_verified_<wedding_id>`, 30 minutes.
- A number can be a login number on only one family per wedding (checked only when a number is added or changed).
- Find your family: 5 lookups per verified number per hour; never more than 3 families; masked numbers as `+91 98•••••321` (country code, first 2 national digits, bullets, last 3).
- At most one pending request per number per wedding. Declined requests are deleted after 30 days.
- All `/w/...` responses send `X-Robots-Tag: noindex, nofollow` and `Referrer-Policy: no-referrer`; the public page shows no guest names, numbers or counts.
- Env vars: `MSG91_AUTH_KEY`, `MSG91_SMS_TEMPLATE_ID`, `MSG91_SMS_SENDER`, `MSG91_WHATSAPP_NUMBER`, `MSG91_WHATSAPP_TEMPLATE`. Missing in production → "Login by phone is not available yet, please contact the hosts", never a crash.
- Code message (EN, and HI for Hindi pages): "Your VivahDesk code for {wedding} is {code}. It expires in 10 minutes. Do not share it." The wording lives in the DLT and WhatsApp templates; the app sends only variables (wedding title, code) and the template language.
- Every new user-facing string in both `config/locales/en.yml` and `hi.yml`, inserted in sorted position by hand. Never run `i18n-tasks normalize`. CI runs `i18n-tasks missing` and `unused`. Edit locale files with UTF-8 (`LANG=en_US.UTF-8`).
- `spec/removed_model_references_spec.rb` forbids new literal `guest/rsvps` / `guest.rsvps` / `\brsvps\b` mentions outside its ALLOWED list: use relative renders (`render "menu"`) and relative `t(".x")` in `guest/rsvps` views; add an ALLOWED pair only for `config/routes.rb` lines (already allowed: `"guest/rsvps#"`).
- Commit messages: one line, conventional prefix, never mention Claude, no trailer lines.
- Verification commands: `bundle exec rspec`, `bin/rubocop`, `bin/brakeman -q --no-pager`, `bundle exec i18n-tasks missing`, `bundle exec i18n-tasks unused`. Database: `docker compose up -d` (Postgres on 5433).

## Review Focus

1. **The same number typed differently** (`98765 43210`, `098765-43210`, `+91 98765 43210`) must reach the same E.164 number for codes, sessions and lookups. Test in Task 3 and Task 6.
2. **A number removed while its guest is logged in** (by the organizer or by a relative) must end that guest's session on the next request and delete its push subscriptions. Test in Task 7.
3. **The same phone invited to two weddings**: a code or session for wedding A must never open wedding B. Test in Task 6.
4. **Discarded family or wedding**: the invite page 404s for a discarded wedding, and live sessions on a discarded family end. Test in Task 5 and Task 7.
5. **Lookup and request endpoints hit directly** without a verified cookie (or with an expired one) redirect to login and create nothing. Test in Task 9.

## Rulings made while planning

- Guests no longer edit member phones in the reply form; phones change only through the Login numbers section (one path for the uniqueness, own-number and logging rules). Organizers still edit phones in their forms.
- A guest-facing uniqueness error is generic ("This number is already used by another guest. Ask the hosts to move it."), so a guest never learns another family's member names. Organizers see the member and family name.
- History rows for login numbers store masked numbers (`Raj Sharma: +91 98•••••321`), so no full number reaches Ask or the history list.
- No separate family calendar file; the public `/w/:invite_token/calendar.ics` serves the same visible events.
- Reminders (WhatsApp template link and push click URL) point to the wedding's invite link.
- Existing push subscriptions (made through old links) are deleted by the migration; every new one belongs to a guest session.
- Phone uniqueness across families is a validation, not a DB constraint (guests have no `wedding_id`); a rare race is caught by the family picker after login.
- `WhatsappLink` becomes the invite share link (`wa.me/?text=` with `{wedding}` and `{link}`; a leftover `{household}` is removed).
- The `token_regenerated` history kind stays readable for old rows.

---

## File Structure

| File | Responsibility |
|---|---|
| `db/migrate/20261201100001_add_invite_token_to_weddings.rb` | `weddings.invite_token` (backfilled, unique) |
| `db/migrate/20261201100002_create_phone_login_codes.rb` | phone code table |
| `db/migrate/20261201100003_create_guest_sessions.rb` | guest sessions + `push_subscriptions.guest_session_id` |
| `db/migrate/20261201100004_create_guest_requests.rb` | requests table |
| `db/migrate/20261201100005_copy_household_phone_to_main_contact.rb` | data migration, `guests.phone` index |
| `db/migrate/20261201100006_remove_household_links.rb` | drops `households.token`, `link_shared_at` (Task 11) |
| `app/services/phone_number.rb` | add `.mask` |
| `app/models/phone_login_code.rb` | issue/verify phone codes |
| `app/services/otp.rb`, `app/services/otp/{sender,log_sender,msg91_sender}.rb` | code delivery |
| `app/models/guest_session.rb` | guest login sessions |
| `app/models/guest_request.rb` | number-change / join requests and their approval |
| `app/services/guests/family_lookup.rb` | name matching for Find your family |
| `app/controllers/concerns/guest_authentication.rb` | wedding lookup, private headers, locale, guest session and verified cookie |
| `app/controllers/guest/invites_controller.rb` | public page + calendar |
| `app/controllers/guest/logins_controller.rb` | phone, code, SMS fallback, family picker, logout |
| `app/controllers/guest/login_numbers_controller.rb` | add/remove login numbers |
| `app/controllers/guest/lookups_controller.rb` | Find your family |
| `app/controllers/guest/requests_controller.rb` | create requests |
| `app/controllers/weddings/guest_requests_controller.rb` | organizer Requests page, approve, decline |
| `app/jobs/guest_cleanup_job.rb` | expired sessions, old codes, old declined requests |
| `app/views/guest/invites/`, `guest/logins/`, `guest/lookups/`, `guest/rsvps/_login_numbers.html.erb`, `weddings/guest_requests/` | views |

---

### Task 1: Schema, invite token and number masking

**Files:**
- Create: the five migrations `20261201100001`…`20261201100005` above
- Modify: `app/models/wedding.rb`, `app/services/phone_number.rb`, `spec/factories/weddings.rb`
- Test: `spec/models/wedding_spec.rb`, `spec/services/phone_number_spec.rb`, `spec/migrations/copy_household_phone_spec.rb` (new)

**Interfaces:**
- Produces:
  - `Wedding#invite_token` (String, `SecureRandom.urlsafe_base64(16)`, generated `on: :create`, always server-side), `Wedding#regenerate_invite_token!`, `Wedding#invite_url -> String` (`"#{app_protocol}://#{app_host}/w/#{invite_token}"`, raises like `Household#guest_url` when `APP_HOST` is blank).
  - `PhoneNumber.mask(e164) -> String` e.g. `"+91 98•••••321"`; returns `""` for blank.
  - Tables:
    - `phone_login_codes`: `wedding_id` (fk, not null), `phone` (not null), `code_digest`, `salt`, `expires_at` (not null), `attempts` int default 0, `used_at`, timestamps; index `[wedding_id, phone]`.
    - `guest_sessions`: `wedding_id`, `household_id` (fks, not null), `phone` (not null), `user_agent`, `ip_address`, `last_seen_at` (not null), timestamps; indexes `[household_id, phone]`, `last_seen_at`.
    - `push_subscriptions.guest_session_id`: bigint, fk `on_delete: :cascade`, indexed. The migration first deletes every existing push subscription.
    - `guest_requests`: `wedding_id` (fk, not null), `kind` (not null), `phone` (not null), `name` (not null), `note` (text), `household_id` (fk, nullable), `status` (not null, default `"pending"`), `decided_by_user_id` (fk to users, nullable), `decided_at`, timestamps; unique partial index `[wedding_id, phone] WHERE status = 'pending'`, index `[wedding_id, status]`.
    - `guests.phone` index.
  - Data migration: for each household with `phone` present whose main contact has no phone, set the main contact's phone to `households.phone` (SQL `UPDATE ... FROM`), unless that number is already on another member in the same wedding.

- [ ] **Step 1: Write failing tests**

```ruby
# spec/services/phone_number_spec.rb
it "masks a number keeping the country code, first two and last three digits" do
  expect(PhoneNumber.mask("+919876543321")).to eq("+91 98•••••321")
  expect(PhoneNumber.mask(nil)).to eq("")
end

# spec/models/wedding_spec.rb
it "gets an unguessable invite token on create and can regenerate it" do
  wedding = create(:wedding)
  old = wedding.invite_token
  expect(old.length).to be >= 22
  wedding.regenerate_invite_token!
  expect(wedding.reload.invite_token).not_to eq(old)
  expect(wedding.invite_url).to eq("http://www.example.com/w/#{wedding.invite_token}")
end

# spec/migrations/copy_household_phone_spec.rb
it "copies the family phone onto a main contact without one" do
  household = create(:household, phone: "+919876543210")
  main = create(:guest, household:)
  other = create(:guest, household:)
  require Rails.root.join("db/migrate/20261201100005_copy_household_phone_to_main_contact.rb")
  CopyHouseholdPhoneToMainContact.new.copy_phones
  expect(main.reload.phone).to eq("+919876543210")
  expect(other.reload.phone).to be_nil
end
```

The migration exposes `copy_phones` (called by `up`) so the spec can run it directly.

- [ ] **Step 2: Run them, expect failures** — `bundle exec rspec spec/services/phone_number_spec.rb spec/models/wedding_spec.rb spec/migrations` → FAIL (no `mask`, no `invite_token`).
- [ ] **Step 3: Write the migrations, run `bin/rails db:migrate`, implement `Wedding` token methods and `PhoneNumber.mask`.** `mask` uses `Phonelib.parse(e164)`: `country_code` and `raw_national`; bullets fill `national.length - 5` places.
- [ ] **Step 4: Run the tests and the full suite** — `bundle exec rspec` → all pass (the `push_subscriptions` factory still works since the column is nullable).
- [ ] **Step 5: Commit** — `git commit -m "feat: invite token, guest login tables and number masking"`

---

### Task 2: Login number rules

**Files:**
- Modify: `app/models/guest.rb`, `app/models/household.rb`, `app/models/wedding.rb`, `app/models/rsvp_change.rb`, `app/services/guests/csv_import.rb`, `app/views/weddings/households/_history.html.erb`, `app/views/weddings/imports/` preview view, locales
- Test: `spec/models/guest_spec.rb`, `spec/models/household_spec.rb`, `spec/models/rsvp_change_spec.rb`, `spec/services/guests/csv_import_spec.rb`

**Interfaces:**
- Consumes: `PhoneNumber.mask` (Task 1).
- Produces:
  - `Household#login_numbers -> Array<String>`: distinct non-nil `guests.phone`, ordered by guest id.
  - `Wedding#households_for_phone(phone) -> ActiveRecord::Relation<Household>`: kept households whose guests have this E.164 phone.
  - `Guest` validation `:phone_unique_in_wedding`: runs only when `phone.present? && will_save_change_to_phone?`; looks for another guest with the same phone in a kept household of the same wedding; adds `errors.add(:phone, :taken_in_wedding, name: other.name, family: other.household.name)`.
  - `RsvpChange::KINDS` adds `login_number_added login_number_removed request_approved request_declined`. (The session-ending callback on `Guest` and the `GuestSession` actor label come in Task 6, with the `GuestSession` class.)
  - CSV import: the household's phone goes on the household **and** on its first member (main contact). If that number is already on a member in this wedding (or on an earlier household in the same file), the member is imported without it and the preview lists a warning `guests.import.warnings.duplicate_phone` ("Line %{line}: %{phone} is already a login number for another guest, so it was left off.").
  - History lines for the four new kinds.

- [ ] **Step 1: Write failing tests**

```ruby
# spec/models/guest_spec.rb
describe "login number uniqueness" do
  let(:wedding) { create(:wedding) }
  let!(:raj) { create(:guest, household: create(:household, wedding:, name: "Sharma"), name: "Raj", phone: "+919876543210") }

  it "rejects the same number on another family in the wedding" do
    guest = build(:guest, household: create(:household, wedding:), phone: "98765 43210")
    expect(guest).not_to be_valid
    expect(guest.errors.details[:phone]).to include(a_hash_including(error: :taken_in_wedding, name: "Raj", family: "Sharma"))
  end

  it "allows it in another wedding and ignores unchanged old duplicates" do
    expect(build(:guest, phone: "+919876543210")).to be_valid
    dup = build(:guest, household: create(:household, wedding:), phone: "+919876543210")
    dup.save!(validate: false)
    expect(dup.reload.update(name: "Renamed")).to be(true)
  end
end

# spec/models/household_spec.rb
it "lists member phones as login numbers and finds households by phone" do
  household = create(:household)
  create(:guest, household:, phone: "+919876543210")
  create(:guest, household:, phone: nil)
  expect(household.login_numbers).to eq([ "+919876543210" ])
  expect(household.wedding.households_for_phone("+919876543210")).to eq([ household ])
  household.discard!
  expect(household.wedding.households_for_phone("+919876543210")).to be_empty
end

# spec/services/guests/csv_import_spec.rb
it "puts the family phone on the main contact and leaves duplicates off with a warning" do
  wedding = create(:wedding)
  create(:guest, household: create(:household, wedding:), phone: "+919876543210")
  csv = "household,guest,phone\nVerma,Anil,+919876543210\nGupta,Rita,+919812345678\n"
  import = Guests::CsvImport.new(wedding, csv)
  expect(import.preview.warnings.map(&:message)).to include(a_string_including("+919876543210"))
  import.commit
  expect(wedding.households.find_by(name: "Gupta").main_contact.phone).to eq("+919812345678")
  expect(wedding.households.find_by(name: "Verma").main_contact.phone).to be_nil
end
```

`Result` gains `warnings` (`Data.define(:rows, :errors, :warnings)`); adjust callers.

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/models/guest_spec.rb spec/models/household_spec.rb spec/services/guests/csv_import_spec.rb` → FAIL.
- [ ] **Step 3: Implement** the validation (error message key `activerecord.errors.models.guest.attributes.phone.taken_in_wedding`: "is already a login number for %{name} (%{family})"), `login_numbers`, `households_for_phone`, the RsvpChange kinds, history lines, and the CSV import change with preview warnings.
- [ ] **Step 4: Run tests** — the three files pass; `bundle exec rspec` all pass.
- [ ] **Step 5: Commit** — `git commit -m "feat: login numbers unique per wedding"`

---

### Task 3: Phone login codes

**Files:**
- Create: `app/models/phone_login_code.rb`
- Test: `spec/models/phone_login_code_spec.rb`

**Interfaces:**
- Produces:
  - `PhoneLoginCode.issue_for(wedding:, phone:) -> String | nil` (nil over the issue limit; nothing created then).
  - `PhoneLoginCode.verify(wedding:, phone:, code:) -> Boolean`; on success marks all of that wedding+phone's live codes used.
  - Constants `LIFETIME = 10.minutes`, `MAX_ATTEMPTS = 5`, `ISSUE_LIMIT = 3`, `ISSUE_WINDOW = 10.minutes`, `VALID_CODES = 3`.
  - `phone` is normalized with `PhoneNumber.normalize` (both methods accept raw input). Issue counter key: `"phone_code_issue:#{wedding.id}:#{SHA256(phone)}"` in `Rails.cache`.

Mirror `LoginCode` (same locking, every candidate checked, `secure_compare`). Do not share code by inheritance; a small duplication is clearer here.

- [ ] **Step 1: Write failing tests**

```ruby
RSpec.describe PhoneLoginCode do
  let(:wedding) { create(:wedding) }

  it "verifies a code once, whatever the number's format" do
    code = described_class.issue_for(wedding:, phone: "98765 43210")
    expect(code).to match(/\A\d{6}\z/)
    expect(described_class.verify(wedding:, phone: "+91 98765-43210", code:)).to be(true)
    expect(described_class.verify(wedding:, phone: "9876543210", code:)).to be(false)
  end

  it "does not accept a code from another wedding" do
    code = described_class.issue_for(wedding:, phone: "9876543210")
    expect(described_class.verify(wedding: create(:wedding), phone: "9876543210", code:)).to be(false)
  end

  it "expires after 10 minutes and locks a code after 5 wrong tries" do
    code = described_class.issue_for(wedding:, phone: "9876543210")
    5.times { described_class.verify(wedding:, phone: "9876543210", code: "000000") }
    expect(described_class.verify(wedding:, phone: "9876543210", code:)).to be(false)
    fresh = described_class.issue_for(wedding:, phone: "9876543210")
    travel 11.minutes do
      expect(described_class.verify(wedding:, phone: "9876543210", code: fresh)).to be(false)
    end
  end

  it "issues at most 3 codes per number in 10 minutes and accepts any of them" do
    codes = 3.times.map { described_class.issue_for(wedding:, phone: "9876543210") }
    expect(described_class.issue_for(wedding:, phone: "9876543210")).to be_nil
    expect(described_class.verify(wedding:, phone: "9876543210", code: codes.first)).to be(true)
  end

  it "stores only a digest" do
    code = described_class.issue_for(wedding:, phone: "9876543210")
    expect(described_class.last.attributes.values.map(&:to_s)).not_to include(code)
  end
end
```

Use `Rails.cache.clear` in a `before` if the test cache store persists counters (check `spec/models/login_code_spec.rb` for the existing pattern and copy it).

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/models/phone_login_code_spec.rb` → FAIL (uninitialized constant).
- [ ] **Step 3: Implement `PhoneLoginCode`.**
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: phone login codes"`

---

### Task 4: Sending codes (Otp senders and MSG91)

**Files:**
- Create: `app/services/otp.rb`, `app/services/otp/sender.rb`, `app/services/otp/log_sender.rb`, `app/services/otp/msg91_sender.rb`
- Modify: `config/environments/{development,test,production}.rb`, `config/initializers/filter_parameter_logging.rb` (add `:code` if not already filtered), `spec/rails_helper.rb`, locales
- Test: `spec/services/otp/log_sender_spec.rb`, `spec/services/otp/msg91_sender_spec.rb`, `spec/services/otp_spec.rb`

**Interfaces:**
- Produces:
  - `Otp.sender -> Otp::Sender` (instance of `Rails.configuration.x.otp_sender.constantize`, memoized per call site; not a global singleton so tests can swap config).
  - `Otp::Sender#deliver(phone:, code:, channel:, wedding_title:, locale:) -> true`, raises `Otp::DeliveryError` on failure. `channel` is `:whatsapp` or `:sms`.
  - `Otp::Sender#channels -> Array<Symbol>`: channels that are configured, in preference order (`[:whatsapp, :sms]` when both).
  - `Otp::LogSender`: `channels` = `[:whatsapp, :sms]`; logs `"[otp] #{channel} to ******#{last4} code=#{code}"` in development only (in test it logs without the code); `Otp::LogSender.deliveries` (class-level Array of `{phone:, code:, channel:, locale:}`) and `.clear`.
  - `Otp::Msg91Sender.new(env: ENV, transport: nil)`; `transport` is a callable `(uri, json_body, headers) -> [status_code_int, body_string]`, default posts with `Net::HTTP` (timeouts 5/5). `channels` includes `:whatsapp` only when `MSG91_AUTH_KEY`, `MSG91_WHATSAPP_NUMBER`, `MSG91_WHATSAPP_TEMPLATE` are present, `:sms` only when `MSG91_AUTH_KEY`, `MSG91_SMS_TEMPLATE_ID`, `MSG91_SMS_SENDER` are present.
  - Config: development and test `config.x.otp_sender = "Otp::LogSender"`; production `ENV["OTP_SENDER"].presence || "Otp::Msg91Sender"`.
  - `spec/rails_helper.rb`: `config.before { Otp::LogSender.clear }`.
  - Request calls (confirm field names against MSG91's current docs before coding; the tests pin what we send):
    - SMS: `POST https://control.msg91.com/api/v5/flow` with header `authkey`, JSON `{ template_id:, sender:, short_url: "0", recipients: [ { mobiles: "<digits without +>", code:, wedding: } ] }`.
    - WhatsApp: `POST https://api.msg91.com/api/v5/whatsapp/whatsapp-outbound-message/bulk/` with header `authkey`, JSON `{ integrated_number:, content_type: "template", payload: { messaging_product: "whatsapp", type: "template", template: { name:, language: { code: locale == "hi" ? "hi" : "en", policy: "deterministic" }, to_and_components: [ { to: [ "<digits>" ], components: { body_1: { type: "text", value: wedding_title }, body_2: { type: "text", value: code } } } ] } } }`.
    - Any non-2xx status, a JSON body with `"type":"error"`, or a network/timeout error → `Otp::DeliveryError`. Never log the code or the full number.

- [ ] **Step 1: Write failing tests**

```ruby
# spec/services/otp/msg91_sender_spec.rb
RSpec.describe Otp::Msg91Sender do
  let(:env) { { "MSG91_AUTH_KEY" => "k", "MSG91_SMS_TEMPLATE_ID" => "t1", "MSG91_SMS_SENDER" => "VIVAHD",
                "MSG91_WHATSAPP_NUMBER" => "919000000000", "MSG91_WHATSAPP_TEMPLATE" => "login_code" } }
  let(:calls) { [] }
  let(:transport) { ->(uri, body, headers) { calls << [ uri.to_s, JSON.parse(body), headers ]; [ 200, '{"type":"success"}' ] } }
  subject(:sender) { described_class.new(env:, transport:) }

  it "lists only configured channels" do
    expect(sender.channels).to eq(%i[whatsapp sms])
    expect(described_class.new(env: env.except("MSG91_WHATSAPP_TEMPLATE"), transport:).channels).to eq(%i[sms])
    expect(described_class.new(env: {}, transport:).channels).to eq([])
  end

  it "sends an SMS through the flow API" do
    sender.deliver(phone: "+919876543210", code: "123456", channel: :sms, wedding_title: "Asha & Ravi", locale: "en")
    uri, body, headers = calls.last
    expect(uri).to eq("https://control.msg91.com/api/v5/flow")
    expect(headers).to include("authkey" => "k")
    expect(body).to include("template_id" => "t1")
    expect(body["recipients"].first).to include("mobiles" => "919876543210", "code" => "123456")
  end

  it "sends WhatsApp through the template API" do
    sender.deliver(phone: "+919876543210", code: "123456", channel: :whatsapp, wedding_title: "Asha & Ravi", locale: "hi")
    uri, body, = calls.last
    expect(uri).to include("whatsapp-outbound-message")
    expect(body.dig("payload", "template", "name")).to eq("login_code")
    expect(body.dig("payload", "template", "language", "code")).to eq("hi")
    expect(body.to_json).to include("123456", "919876543210")
  end

  it "raises DeliveryError on a provider error or timeout" do
    failing = described_class.new(env:, transport: ->(*) { [ 400, '{"type":"error"}' ] })
    expect { failing.deliver(phone: "+919876543210", code: "1", channel: :sms, wedding_title: "x", locale: "en") }.to raise_error(Otp::DeliveryError)
    timing_out = described_class.new(env:, transport: ->(*) { raise Net::ReadTimeout })
    expect { timing_out.deliver(phone: "+919876543210", code: "1", channel: :sms, wedding_title: "x", locale: "en") }.to raise_error(Otp::DeliveryError)
  end
end

# spec/services/otp/log_sender_spec.rb
it "records deliveries for tests" do
  Otp::LogSender.new.deliver(phone: "+919876543210", code: "123456", channel: :whatsapp, wedding_title: "W", locale: "en")
  expect(Otp::LogSender.deliveries.last).to include(phone: "+919876543210", code: "123456", channel: :whatsapp)
end
```

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/services/otp` → FAIL.
- [ ] **Step 3: Implement** the four files and config lines.
- [ ] **Step 4: Run** → PASS; `bundle exec rspec spec/config` still passes (add an expectation in `spec/config/whatsapp_settings_spec.rb`'s style that production defaults `otp_sender` to `"Otp::Msg91Sender"`).
- [ ] **Step 5: Commit** — `git commit -m "feat: send login codes by WhatsApp and SMS through MSG91"`

---

### Task 5: Public invite page

**Files:**
- Create: `app/controllers/concerns/guest_authentication.rb`, `app/controllers/guest/invites_controller.rb`, `app/views/guest/invites/show.html.erb`, `app/views/guest/invites/invalid.html.erb`
- Modify: `config/routes.rb`, `config/initializers/rack_attack.rb`, `app/views/layouts/guest.html.erb`, locales
- Test: `spec/requests/guest_invites_spec.rb`, `spec/requests/guest_security_spec.rb`

**Interfaces:**
- Produces:
  - Routes (all `format: false` except the `.ics`):
    - `GET /w/:invite_token` → `guest/invites#show`, helper `guest_invite_path(invite_token:)`
    - `GET /w/:invite_token/calendar.ics` → `guest/invites#calendar`, helper `guest_invite_calendar_path`
  - `GuestAuthentication` concern (included by every `Guest::*` controller): `allow_unauthenticated_access`; `prepend_before_action :set_private_headers, :load_wedding`; `layout "guest"`; `@wedding` = `Wedding.kept.find_by(invite_token: params[:invite_token])` or render `guest/invites/invalid` with 404 (locale from `?locale=` or default); `set_locale` uses `?locale=`, then the household's locale when one is resolved, then `@wedding.default_locale`; `chosen_locale` helper (moved from `Guest::RsvpsController`). Later tasks add the session helpers here.
  - The page: hero, event stories, "Add all to calendar" link, and a primary `btn btn-primary btn-block` **"Reply / update my family"** linking to `new_guest_login_path`. This task adds that route (`GET /w/:invite_token/login` → `guest/logins#new`) with a `Guest::LoginsController#new` that renders a placeholder; Task 6 fills it in.
  - Shared partials move to `app/views/guest/shared/`: `_hero.html.erb` (locals `wedding:, household: nil`; shows `for_household` only with a household), `_stories.html.erb` (locals `events:, wedding:`), and the existing `_event` and `_menu`. Their translation keys move from `guest.rsvps.*` to `guest.shared.*` (EN + HI) and use relative `t(".x")`. Both the family page and the invite page render `"guest/shared/..."`, which avoids the forbidden `guest/rsvps` literal.
  - Layout: render the Ask box only when `@household` is present.
  - Rack::Attack: `GUEST_PREFIX = %r{\A/+w/+}`, `GUEST_PATH = %r{\A/+w/+([A-Za-z0-9_-]+)}`; `guest/ip` stays 60/min; `guest/token` becomes 300/min (one link now serves the whole family group); new `guest/code_send` throttle: 10 per hour per `"#{ip}:#{token}"` for `POST /w/:token/login` (exact path); new `guest/code_verify`: 30 per 10 minutes per ip for `POST /w/:token/login/verify`. The old `/i/` patterns stay until Task 7.

- [ ] **Step 1: Write failing tests**

```ruby
# spec/requests/guest_invites_spec.rb
RSpec.describe "Public invite page", type: :request do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let!(:sangeet) { create(:event, wedding:, name: "Sangeet", venue_name: "Rose Hall") }
  let!(:hidden) { create(:event, wedding:, name: "Secret Brunch", visible_to_guests: false) }
  let!(:household) { create(:household, wedding:, name: "Sharma family").tap { |h| create(:guest, household: h, name: "Raj", phone: "+919876543210") } }

  it "shows public details only, with private headers" do
    get guest_invite_path(invite_token: wedding.invite_token)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Asha &amp; Ravi", "Sangeet", "Rose Hall", "Reply / update my family")
    expect(response.body).not_to include("Secret Brunch", "Sharma family", "Raj", "98765")
    expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
    expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
  end

  it "serves the visible events as a calendar file" do
    get guest_invite_calendar_path(invite_token: wedding.invite_token)
    expect(response.media_type).to eq("text/calendar")
    expect(response.body).to include("Sangeet")
    expect(response.body).not_to include("Secret Brunch")
  end

  it "returns the same neutral 404 for an unknown token or a deleted wedding" do
    get guest_invite_path(invite_token: "nope")
    expect(response).to have_http_status(:not_found)
    wedding.soft_delete!
    get guest_invite_path(invite_token: wedding.invite_token)
    expect(response).to have_http_status(:not_found)
  end

  it "renders in Hindi with ?locale=hi" do
    get guest_invite_path(invite_token: wedding.invite_token, locale: "hi")
    expect(response.body).to include('lang="hi"')
  end
end
```

In `guest_security_spec.rb`, add: 301 requests to the same invite token in a minute → the 301st is 429; 11 code-send POSTs from one IP to one token in an hour → the 11th is 429 (copy the existing throttle test setup there, including its cache store handling).

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/requests/guest_invites_spec.rb spec/requests/guest_security_spec.rb` → FAIL.
- [ ] **Step 3: Implement** concern, controller, partial moves, views, routes, throttles, locale keys (`guest.invites.show.reply`, `.add_all`, `.nothing_yet`; `guest.invites.invalid.*`).
- [ ] **Step 4: Run** → PASS; `bundle exec rspec` all pass (family page still on `/i/` and still renders through the moved partials).
- [ ] **Step 5: Commit** — `git commit -m "feat: public wedding invite page"`

---

### Task 6: Guest login, sessions and the family picker

**Files:**
- Create: `app/models/guest_session.rb`, `app/controllers/guest/logins_controller.rb`, `app/views/guest/logins/{new,choose}.html.erb`
- Modify: `app/controllers/concerns/guest_authentication.rb`, `app/models/guest.rb` (session-ending callback), `app/models/household.rb` (`has_many :guest_sessions, dependent: :delete_all`; `discard!` also deletes sessions), `app/models/rsvp_change.rb` (GuestSession actor label), `app/models/push_subscription.rb` (`belongs_to :guest_session, optional: true`), `config/routes.rb`, `spec/support/request_helpers.rb`, locales
- Test: `spec/models/guest_session_spec.rb`, `spec/requests/guest_logins_spec.rb`

**Interfaces:**
- Consumes: `PhoneLoginCode` (Task 3), `Otp.sender` (Task 4), `Wedding#households_for_phone`, `Household#login_numbers` (Task 2), `GuestAuthentication` (Task 5).
- Produces:
  - `GuestSession`: `belongs_to :wedding, :household`; `has_many :push_subscriptions, dependent: :delete_all`; `LIFETIME = 90.days`; `#usable? -> Boolean` (wedding kept, household kept, `household.login_numbers.include?(phone)`, `last_seen_at > LIFETIME.ago`); `#seen!` (updates `last_seen_at` only when older than 1 hour).
  - `RsvpChange.actor_label(guest_session)` → `"family (+91 98•••••321)"`.
  - `Guest` `after_commit :end_sessions_for_dropped_phone, on: %i[update destroy]`: when the previous phone is no longer on any guest of that household, `GuestSession.where(household_id:, phone: previous).destroy_all`.
  - Routes:
    - `GET  /w/:invite_token/login` → `logins#new` (`new_guest_login_path`): phone form, or the code form when a pending phone is in `session["guest_pending_phone_#{wedding.id}"]`.
    - `POST /w/:invite_token/login` → `logins#create` (`guest_login_path`), params `phone`, `channel` (`"whatsapp"` | `"sms"`).
    - `POST /w/:invite_token/login/verify` → `logins#verify` (`verify_guest_login_path`), param `code`.
    - `DELETE /w/:invite_token/login/pending` → `logins#change_number` (clears the pending phone).
    - `GET|POST /w/:invite_token/login/choose` → `logins#choose` / `logins#pick` (`choose_guest_login_path`), param `household_id`.
    - `DELETE /w/:invite_token/login` → `logins#destroy` (log out).
  - `GuestAuthentication` helpers: `current_guest_session` (from `cookies.signed["vd_guest_#{@wedding.id}"]`, scoped to `@wedding`, `usable?` else destroyed + cookie deleted → nil; calls `seen!`), `start_guest_session(household, phone)` (creates record with `user_agent`, `ip_address`, `last_seen_at: Time.current`; cookie `{ value: id, httponly: true, same_site: :lax, expires: 90.days }`), `require_guest_session` (redirects to `new_guest_login_path` with notice `guest.logins.please_log_in`), `verified_phone` / `remember_verified_phone(phone)` / `forget_verified_phone` (encrypted cookie `vd_verified_#{@wedding.id}`, `expires: 30.minutes`).
  - Behaviour:
    - `create`: invalid number → re-render `new` 422 with `guest.logins.invalid_phone`. `Otp.sender.channels` empty → render `new` with `guest.logins.unavailable` ("Login by phone is not available yet, please contact the hosts"). Channel = requested if configured, else first configured. `code = PhoneLoginCode.issue_for(...)`; deliver only when `code`; on `Otp::DeliveryError` → alert `guest.logins.send_failed_try_sms` (WhatsApp, when SMS is configured) or `guest.logins.send_failed` ("We couldn't send the code. Please try again."). Same redirect and notice (`guest.logins.code_sent`, naming the channel and the masked number) whether or not the number is on a family.
    - `verify`: wrong code → code form with `guest.logins.invalid_code`. Right code → clear pending phone; then by `households_for_phone(phone)` count: 1 → `start_guest_session` → redirect `guest_rsvp_path` (Task 7; until then redirect to `guest_invite_path`); >1 → `remember_verified_phone`, redirect `choose`; 0 → `remember_verified_phone`, redirect `guest_lookup_path` (Task 9; until then `guest_invite_path`).
    - `choose`/`pick`: need `verified_phone`; list `households_for_phone(verified_phone)` by name; `pick` with an id outside that list → 404; else `forget_verified_phone`, `start_guest_session`.
    - `destroy`: destroy session (push subscriptions go with it), delete cookie, redirect to `guest_invite_path` with notice `guest.logins.logged_out`.
    - Code form: 6-digit input with `inputmode="numeric" autocomplete="one-time-code"`, a "Send by SMS instead" button (POST `create` with hidden `phone` and `channel=sms`, shown only when SMS is configured and the last send was WhatsApp), a "Use a different number" button.
    - The phone form shows "+91" hint text and `type="tel" autocomplete="tel"`.
  - New `spec/support/guest_helpers.rb`:
    - `guest_log_in(wedding, phone)` (request specs): POST create, read the code from `Otp::LogSender.deliveries.last[:code]`, POST verify.
    - `create_guest_session(household: nil, phone: "+919876543210", last_seen_at: Time.current) -> GuestSession`: builds a household with a member holding `phone` when none is given.
  - `Household#discard!` deletes its guest sessions with `delete_all`; the `on_delete: :cascade` foreign key removes their push subscriptions.

- [ ] **Step 1: Write failing tests**

```ruby
# spec/requests/guest_logins_spec.rb
RSpec.describe "Guest login", type: :request do
  let(:wedding) { create(:wedding) }
  let(:token) { wedding.invite_token }
  let!(:household) { create(:household, wedding:, name: "Sharma family") }
  let!(:raj) { create(:guest, household:, name: "Raj", phone: "+919876543210") }

  def send_code(phone, channel: nil) = post(guest_login_path(invite_token: token), params: { phone:, channel: }.compact)
  def last_code = Otp::LogSender.deliveries.last[:code]

  it "sends a WhatsApp code and opens the family for a login number typed any way" do
    send_code("98765 43210")
    expect(Otp::LogSender.deliveries.last).to include(phone: "+919876543210", channel: :whatsapp)
    post verify_guest_login_path(invite_token: token), params: { code: last_code }
    expect(GuestSession.last).to have_attributes(household_id: household.id, phone: "+919876543210")
    expect(cookies["vd_guest_#{wedding.id}"]).to be_present
  end

  it "answers a known and an unknown number the same way before the code" do
    send_code("+919876543210"); known = [ response.status, response.location ]
    follow_redirect!; known_body = response.body.gsub(/98•+210/, "")
    send_code("+919811111222"); unknown = [ response.status, response.location ]
    follow_redirect!; unknown_body = response.body.gsub(/98•+222/, "")
    expect(unknown).to eq(known)
    expect(unknown_body).to eq(known_body)
    expect(Otp::LogSender.deliveries.size).to eq(2)
  end

  it "can resend by SMS" do
    send_code("9876543210", channel: "sms")
    expect(Otp::LogSender.deliveries.last[:channel]).to eq(:sms)
  end

  it "sends an unknown verified number to Find your family without a session" do
    send_code("9811111222")
    post verify_guest_login_path(invite_token: token), params: { code: last_code }
    expect(GuestSession.count).to eq(0)
  end

  it "lets a number on two families pick one of them only" do
    other = create(:household, wedding:, name: "Verma family")
    create(:guest, household: other, name: "Raj V").update_column(:phone, "+919876543210")
    send_code("9876543210")
    post verify_guest_login_path(invite_token: token), params: { code: last_code }
    expect(response).to redirect_to(choose_guest_login_path(invite_token: token))
    post choose_guest_login_path(invite_token: token), params: { household_id: create(:household, wedding:).id }
    expect(response).to have_http_status(:not_found)
    post choose_guest_login_path(invite_token: token), params: { household_id: other.id }
    expect(GuestSession.last.household).to eq(other)
  end

  it "does not log a code for wedding A into wedding B" do
    other_wedding = create(:wedding)
    create(:guest, household: create(:household, wedding: other_wedding), phone: "+919876543210")
    send_code("9876543210")
    post verify_guest_login_path(invite_token: other_wedding.invite_token), params: { code: last_code }
    expect(GuestSession.count).to eq(0)
  end

  it "shows 'not available yet' when no channel is configured" do
    allow(Otp).to receive(:sender).and_return(instance_double(Otp::Sender, channels: []))
    send_code("9876543210")
    expect(response.body).to include("Login by phone is not available yet")
  end

  it "logs out and ends the session" do
    guest_log_in(wedding, "9876543210")
    delete guest_login_path(invite_token: token)
    expect(GuestSession.count).to eq(0)
  end
end

# spec/models/guest_session_spec.rb
it "ends when the number leaves the family, the family is discarded or 90 days pass" do
  raj = create(:guest, phone: "+919876543210")
  session = create_guest_session(household: raj.household)
  expect(session.usable?).to be(true)
  travel(91.days) { expect(session.reload.usable?).to be(false) }
  raj.update!(phone: "+919811111222")
  expect(GuestSession.exists?(session.id)).to be(false)
end
```

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/requests/guest_logins_spec.rb spec/models/guest_session_spec.rb` → FAIL.
- [ ] **Step 3: Implement** model, callback, concern helpers, controller, views (Noir Aurora: `card-ornate`, `btn btn-primary btn-block`, large inputs), routes, locale keys (`guest.logins.*`).
- [ ] **Step 4: Run** → PASS; `bundle exec rspec` all pass.
- [ ] **Step 5: Commit** — `git commit -m "feat: guest login with phone codes"`

---

### Task 7: Family pages behind the guest session

**Files:**
- Modify: `config/routes.rb`, `app/controllers/guest/rsvps_controller.rb`, `app/controllers/guest/asks_controller.rb`, `app/controllers/guest/push_subscriptions_controller.rb`, `app/controllers/guest/logins_controller.rb` (redirect to the family page), `app/helpers/asks_helper.rb`, `app/views/guest/rsvps/{show,_reminders,_member_fields,_response_form}.html.erb`, `app/views/layouts/guest.html.erb`, `app/services/households/submit_response.rb`, `app/services/reminders/message.rb`, `app/services/reminders/dispatch.rb`, `app/services/whatsapp_link.rb` callers untouched until Task 11, `config/initializers/rack_attack.rb` (drop `/i/` patterns), locales
- Rewrite: `spec/requests/guest_rsvps_spec.rb`, `guest_asks_spec.rb`, `push_subscriptions_spec.rb`, `guest_calendar_spec.rb` (→ covered by Task 5; delete), `guest_security_spec.rb`, `spec/system/guest_rsvp_spec.rb`, `spec/services/reminders/*`, `spec/services/ask/*` where they build `/i/` paths

**Interfaces:**
- Consumes: `GuestAuthentication#current_guest_session`, `#require_guest_session`, `guest_log_in` helper (Task 6).
- Produces:
  - Routes (replace every `/i/:token` route; keep controller names, so `config/routes.rb` lines keep the allowed `"guest/rsvps#"` text):
    - `GET|PATCH /w/:invite_token/family` → `guest/rsvps#show|update`, helper `guest_rsvp_path(invite_token:)`
    - `POST /w/:invite_token/family/asks` (`guest_asks_path`), `GET /w/:invite_token/family/asks/:id` (`guest_ask_path`)
    - `POST|DELETE /w/:invite_token/family/push_subscription` (`guest_push_subscription_path`)
  - `Guest::RsvpsController`: `include GuestAuthentication`; `before_action :require_guest_session`; `@household = current_guest_session.household`; `calendar` action removed; links use `invite_token: @wedding.invite_token`; the page gets a "Log out" `button_to` (DELETE `guest_login_path`).
  - `Households::SubmitResponse`: guest submissions ignore `phone` (`member_attrs` drops it unless `organizer?`); `actor:` may be a `GuestSession`.
  - Guest `_member_fields`: the phone field renders only when `organizer`.
  - Push: `create` sets `guest_session: current_guest_session` along with `household`.
  - `Reminders::Message#template_params` and `Reminders::Dispatch` push URL use `household.wedding.invite_url`.
  - `AsksHelper`: `guest_ask_path(invite_token: ask_question.household.wedding.invite_token, id:)`.

- [ ] **Step 1: Rewrite the request specs first** (they fail against `/i/`). Keep every existing behaviour test, switching setup to `guest_log_in(wedding, raj_phone)` and paths to `invite_token:`. Add:

```ruby
it "sends a visitor without a session to login" do
  get guest_rsvp_path(invite_token: wedding.invite_token)
  expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
end

it "logs the guest out on the next request after an organizer removes their number, and drops their push subscriptions" do
  guest_log_in(wedding, "9876543210")
  post guest_push_subscription_path(invite_token: wedding.invite_token), params: push_params # the params used in today's push_subscriptions_spec
  raj.update!(phone: nil)
  get guest_rsvp_path(invite_token: wedding.invite_token)
  expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
  expect(PushSubscription.count).to eq(0)
end

it "ends sessions of a discarded family" do
  guest_log_in(wedding, "9876543210")
  household.discard!
  get guest_rsvp_path(invite_token: wedding.invite_token)
  expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
end

it "ignores a member phone sent in the reply form" do
  guest_log_in(wedding, "9876543210")
  patch guest_rsvp_path(invite_token: wedding.invite_token), params: { response: "attending", travel: travel,
        members: [ { id: raj.id, name: "Raj", phone: "+919811111222" } ] }
  expect(raj.reload.phone).to eq("+919876543210")
end

it "records changes as the family's masked number" do
  guest_log_in(wedding, "9876543210")
  patch guest_rsvp_path(invite_token: wedding.invite_token), params: { response: "declined" }
  expect(RsvpChange.last.actor_label).to eq("family (+91 98•••••210)")
end

# spec/services/reminders/message_spec.rb
it "links to the wedding invite" do
  expect(Reminders::Message.new(event, household).template_params.last).to eq(household.wedding.invite_url)
end
```

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/requests spec/services/reminders spec/system/guest_rsvp_spec.rb` → FAIL.
- [ ] **Step 3: Implement** the route switch and controller/view/service changes; remove the `/i/` routes and Rack::Attack patterns.
- [ ] **Step 4: Run** → `bundle exec rspec` all pass (including `removed_model_references_spec`).
- [ ] **Step 5: Commit** — `git commit -m "feat: family page behind phone login"`

---

### Task 8: Login numbers section on the family page

**Files:**
- Create: `app/controllers/guest/login_numbers_controller.rb`, `app/views/guest/rsvps/_login_numbers.html.erb`
- Modify: `config/routes.rb`, `app/views/guest/rsvps/show.html.erb`, locales
- Test: `spec/requests/guest_login_numbers_spec.rb`

**Interfaces:**
- Consumes: `current_guest_session` (Task 6), `Household#login_numbers`, Guest uniqueness error `:taken_in_wedding` (Task 2), `RsvpChange` kinds (Task 2).
- Produces:
  - Routes: `POST /w/:invite_token/family/login_numbers` (`guest_login_numbers_path`), `DELETE /w/:invite_token/family/login_numbers/:id` (`guest_login_number_path`, `id` = guest id).
  - `create` params: `phone` plus either `guest_id` (an existing member of this household without a phone) or `name` (new member: `added_by_guest: true`, `age_group: "adult"`). Wrapped in `Household.transaction { household.lock! ... }`. Invalid phone → `guest.login_numbers.invalid_phone`; `:taken_in_wedding` → generic `guest.login_numbers.taken` ("This number is already used by another guest. Ask the hosts to move it."). Success → `RsvpChange` `login_number_added`, `new_value: "#{name}: #{PhoneNumber.mask(phone)}"`, actor the session; redirect to `guest_rsvp_path(anchor: "login-numbers")` with notice.
  - `destroy`: refuse (403 + alert `guest.login_numbers.cannot_remove_own`) when the member's phone equals `current_guest_session.phone` or it is the household's last login number; else set phone nil, log `login_number_removed` with `old_value` masked. The member stays.
  - Section (`id="login-numbers"`) lists each member with a phone: name, full number (the family sees its own numbers), and a Remove button except on the logged-in number (labelled "You're logged in with this number"). Below: a form with a member select (members without a phone, plus "Someone new" which shows a name field via a tiny Stimulus toggle or a plain `<details>`), a `tel` input and an Add button. Short explainer: "Anyone with one of these numbers can log in and change your family's reply."

- [ ] **Step 1: Write failing tests**

```ruby
RSpec.describe "Login numbers", type: :request do
  let(:wedding) { create(:wedding) }
  let(:token) { wedding.invite_token }
  let!(:household) { create(:household, wedding:) }
  let!(:raj) { create(:guest, household:, name: "Raj", phone: "+919876543210") }
  let!(:sita) { create(:guest, household:, name: "Sita") }
  before { guest_log_in(wedding, "9876543210") }

  it "adds a number to an existing member and logs it masked" do
    post guest_login_numbers_path(invite_token: token), params: { guest_id: sita.id, phone: "98111 11222" }
    expect(sita.reload.phone).to eq("+919811111222")
    expect(RsvpChange.last).to have_attributes(kind: "login_number_added", new_value: "Sita: +91 98•••••222")
  end

  it "adds a new member with a number" do
    post guest_login_numbers_path(invite_token: token), params: { name: "Aarav", phone: "9811111333" }
    expect(household.guests.find_by(name: "Aarav")).to have_attributes(phone: "+919811111333", added_by_guest: true)
  end

  it "refuses a number used by another family without naming it" do
    create(:guest, household: create(:household, wedding:, name: "Verma family"), name: "Anil", phone: "+919811111444")
    post guest_login_numbers_path(invite_token: token), params: { guest_id: sita.id, phone: "9811111444" }
    follow_redirect!
    expect(response.body).to include("already used by another guest")
    expect(response.body).not_to include("Verma", "Anil")
    expect(sita.reload.phone).to be_nil
  end

  it "removes another number but never the one logged in" do
    sita.update!(phone: "+919811111222")
    delete guest_login_number_path(invite_token: token, id: sita.id)
    expect(sita.reload.phone).to be_nil
    delete guest_login_number_path(invite_token: token, id: raj.id)
    expect(response).to have_http_status(:forbidden)
    expect(raj.reload.phone).to eq("+919876543210")
  end

  it "cannot touch another family's member" do
    stranger = create(:guest, household: create(:household, wedding:), phone: "+919811111555")
    delete guest_login_number_path(invite_token: token, id: stranger.id)
    expect(response).to have_http_status(:not_found)
  end
end
```

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/requests/guest_login_numbers_spec.rb` → FAIL.
- [ ] **Step 3: Implement** controller, partial, routes, locale keys (`guest.login_numbers.*`, rendered with relative `t(".x")` inside the partial).
- [ ] **Step 4: Run** → PASS; `bundle exec rspec` all pass.
- [ ] **Step 5: Commit** — `git commit -m "feat: families manage their login numbers"`

---

### Task 9: Find your family and guest requests

**Files:**
- Create: `app/models/guest_request.rb`, `app/services/guests/family_lookup.rb`, `app/controllers/guest/lookups_controller.rb`, `app/controllers/guest/requests_controller.rb`, `app/views/guest/lookups/{show,results}.html.erb`
- Modify: `app/models/wedding.rb` (`has_many :guest_requests, dependent: :delete_all`), `app/models/household.rb` (`has_many :guest_requests, dependent: :nullify`), `app/controllers/guest/logins_controller.rb` (0-family redirect → lookup), `config/routes.rb`, locales
- Test: `spec/models/guest_request_spec.rb`, `spec/services/guests/family_lookup_spec.rb`, `spec/requests/guest_lookups_spec.rb`

**Interfaces:**
- Consumes: `verified_phone` / `remember_verified_phone` (Task 6), `PhoneNumber.mask` (Task 1), `Household#login_numbers` (Task 2).
- Produces:
  - `GuestRequest`: `KINDS = %w[number_change join]`, `STATUSES = %w[pending approved declined]` (enums with `validate: true`); `belongs_to :wedding`, `belongs_to :household, optional: true`, `belongs_to :decided_by, class_name: "User", optional: true`; `include NormalizesPhone`; validates `name` presence ≤100, `note` ≤300, `household` present iff `number_change` and in the same wedding and kept; uniqueness of a pending request per `[wedding_id, phone]` (validation plus the DB partial index; rescue `RecordNotUnique` in the controller). Scopes `pending`, `recent`. `.latest_for(wedding:, phone:)`.
  - `Guests::FamilyLookup.call(wedding:, name:) -> Array<Match>` where `Match = Data.define(:household, :masked_numbers)`. Matching: name squished and downcased; a household matches when any member's squished downcased name equals it, or the typed text has at least two words and its first and last words are both whole words of a member's name. Exact matches first, then by household id; at most `LIMIT = 3`. Only kept households; `masked_numbers` = `household.login_numbers.map { PhoneNumber.mask(_1) }`. Typed names shorter than 2 characters return `[]`.
  - Routes: `GET /w/:invite_token/find` (`guest_lookup_path`) → `lookups#show`; `POST /w/:invite_token/find` → `lookups#create`; `POST /w/:invite_token/requests` (`guest_requests_path`) → `requests#create`.
  - Both controllers: no `verified_phone` → redirect to `new_guest_login_path` with `guest.logins.please_log_in`. A pending request for `verified_phone` → render the waiting page ("Your request is waiting for the hosts"). The latest request declined (and none newer) → the lookup page also shows "The hosts could not approve this, please contact them."
  - `lookups#create`: per-number limit `5` per hour (cache key `"guest_lookup:#{wedding.id}:#{SHA256(phone)}"`); over the limit → alert `guest.lookups.too_many`, nothing searched. Renders `results` with each match's family name, masked numbers, a "One of these is my family's number" link (DELETE pending phone via `logins#change_number`, then the phone form), and an "Ask to add my number to this family" form (hidden `kind=number_change`, `household_id`, `name`, optional `note`). Always shows "I'm not on the list, ask to join" (kind `join`, `name`, `note`). The results page never shows member names other than what the guest typed.
  - `spec/support/guest_helpers.rb` gains `verify_unknown(wedding, phone)`: send a code to a number on no family and verify it, leaving the verified cookie set.
  - `requests#create`: creates with `phone: verified_phone`; success → waiting page; `forget_verified_phone` is NOT called (the guest may come back within 30 minutes and see the waiting state).

- [ ] **Step 1: Write failing tests**

```ruby
# spec/services/guests/family_lookup_spec.rb
RSpec.describe Guests::FamilyLookup do
  let(:wedding) { create(:wedding) }
  let!(:sharma) { create(:household, wedding:, name: "Sharma family") }
  before do
    create(:guest, household: sharma, name: "Raj  Kumar Sharma", phone: "+919876543210")
    create(:guest, household: sharma, name: "Aarav Sharma")
  end

  it "matches a full name or first and last name, and masks numbers" do
    [ "aarav sharma", "Raj Sharma", " RAJ KUMAR SHARMA " ].each do |typed|
      expect(described_class.call(wedding:, name: typed).map(&:household)).to eq([ sharma ])
    end
    expect(described_class.call(wedding:, name: "Raj Sharma").first.masked_numbers).to eq([ "+91 98•••••210" ])
  end

  it "needs two words for a partial match and returns at most 3 families" do
    expect(described_class.call(wedding:, name: "Sharma")).to be_empty
    4.times { |i| create(:guest, household: create(:household, wedding:), name: "Ravi Sharma") }
    expect(described_class.call(wedding:, name: "Ravi Sharma").size).to eq(3)
  end
end

# spec/requests/guest_lookups_spec.rb (key cases)
it "redirects to login without a verified number and creates nothing" do
  post guest_requests_path(invite_token: token), params: { kind: "join", name: "Ravi" }
  expect(response).to redirect_to(new_guest_login_path(invite_token: token))
  expect(GuestRequest.count).to eq(0)
end

it "lets a verified unknown number ask to join and then shows the waiting page" do
  verify_unknown(wedding, "9811111222")  # local helper: send code + verify for a number on no family
  post guest_requests_path(invite_token: token), params: { kind: "join", name: "Ravi", note: "College friend" }
  expect(GuestRequest.last).to have_attributes(kind: "join", phone: "+919811111222", status: "pending")
  get guest_lookup_path(invite_token: token)
  expect(response.body).to include("waiting for the hosts")
end

it "allows 5 lookups an hour per number" do
  verify_unknown(wedding, "9811111222")
  6.times { post guest_lookup_path(invite_token: token), params: { name: "Raj Sharma" } }
  expect(response.body).to include(I18n.t("guest.lookups.too_many"))
end

it "forgets the verified number after 30 minutes" do
  verify_unknown(wedding, "9811111222")
  travel(31.minutes) { get guest_lookup_path(invite_token: token) }
  expect(response).to redirect_to(new_guest_login_path(invite_token: token))
end

# spec/models/guest_request_spec.rb
it "allows one pending request per number per wedding" do
  create(:guest_request, phone: "+919811111222", wedding:)
  expect(build(:guest_request, phone: "9811111222", wedding:)).not_to be_valid
end
```

Add a `guest_request` factory (`kind "join"`, `name`, `phone`, `wedding`).

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/models/guest_request_spec.rb spec/services/guests/family_lookup_spec.rb spec/requests/guest_lookups_spec.rb` → FAIL.
- [ ] **Step 3: Implement** model, service, controllers, views, routes, locale keys (`guest.lookups.*`, `guest.requests.*`).
- [ ] **Step 4: Run** → PASS; `bundle exec rspec` all pass.
- [ ] **Step 5: Commit** — `git commit -m "feat: find your family and ask the hosts"`

---

### Task 10: Organizer Requests page

**Files:**
- Create: `app/controllers/weddings/guest_requests_controller.rb`, `app/views/weddings/guest_requests/index.html.erb`, `app/views/weddings/guest_requests/_request.html.erb`
- Modify: `app/models/guest_request.rb` (approve/decline), `config/routes.rb`, `app/views/weddings/show.html.erb`, `app/views/weddings/dashboards/show.html.erb`, locales
- Test: `spec/models/guest_request_spec.rb`, `spec/requests/guest_requests_spec.rb`

**Interfaces:**
- Consumes: `GuestRequest` (Task 9), Guest uniqueness (Task 2), `RsvpChange.actor_label(User)`.
- Produces:
  - `GuestRequest#approve!(by:, guest_id: nil, household_id: nil) -> Guest`, raising `ActiveRecord::RecordInvalid` (with the guest's phone error) when the number is now taken. In one transaction:
    - `number_change`: `guest_id` (a member of `household`) → set its phone; otherwise create a member in `household` named `name`, `reviewed_at: now`.
    - `join`: `household_id` (kept household of the wedding) → create a member there; otherwise create a household `name: name`, `side: "both"` with the requester as its first member (main contact).
    - Sets `status: "approved"`, `decided_by`, `decided_at`; logs `request_approved` (`new_value: "#{name}: #{PhoneNumber.mask(phone)}"`) on the household touched, actor `by`.
  - `GuestRequest#decline!(by:)`: status `declined`, `decided_by`, `decided_at`; logs `request_declined` when `household` is set.
  - Routes: `resources :guest_requests, only: :index, path: "requests" do member { post :approve; post :decline } end` inside the wedding scope → `wedding_guest_requests_path`, `approve_wedding_guest_request_path`, `decline_wedding_guest_request_path`.
  - Page: pending requests first (kind, name, full phone, note, time, and for number changes the family name), each with an approve form (number change: radio list of that family's members plus "Add as a new member"; join: radio "New family" or a `select` of kept households by name) and a Decline button with `turbo_confirm`. Below, the 20 most recent decided requests. Only pending requests can be decided (else redirect with alert `weddings.guest_requests.already_decided`).
  - Wedding page and dashboard: a "Requests" link with the pending count badge when count > 0 (`Current.wedding.guest_requests.pending.count`).

- [ ] **Step 1: Write failing tests**

```ruby
# spec/models/guest_request_spec.rb
describe "#approve!" do
  let(:wedding) { create(:wedding) }
  let(:owner) { create(:user) }
  let(:household) { create(:household, wedding:) }
  let!(:sita) { create(:guest, household:, name: "Sita") }

  it "puts a number-change number on the chosen member" do
    request = create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222", name: "Sita")
    request.approve!(by: owner, guest_id: sita.id)
    expect(sita.reload.phone).to eq("+919811111222")
    expect(request.reload).to have_attributes(status: "approved", decided_by: owner)
    expect(household.rsvp_changes.last.kind).to eq("request_approved")
  end

  it "creates a new family for a join" do
    request = create(:guest_request, wedding:, kind: "join", phone: "+919811111333", name: "Ravi")
    guest = request.approve!(by: owner)
    expect(guest.household).to have_attributes(name: "Ravi", wedding:)
    expect(guest).to have_attributes(phone: "+919811111333", main_contact: true)
  end

  it "fails when the number was taken meanwhile" do
    create(:guest, household: create(:household, wedding:), phone: "+919811111333")
    request = create(:guest_request, wedding:, kind: "join", phone: "+919811111333", name: "Ravi")
    expect { request.approve!(by: owner) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(request.reload.status).to eq("pending")
  end
end

# spec/requests/guest_requests_spec.rb
it "lets an organizer decline, and the guest sees it on next verify" do
  sign_in(organizer)  # membership role "organizer"
  request = create(:guest_request, wedding:, kind: "join", phone: "+919811111222", name: "Ravi")
  post decline_wedding_guest_request_path(wedding, request)
  expect(request.reload.status).to eq("declined")
  verify_unknown(wedding, "9811111222")
  get guest_lookup_path(invite_token: wedding.invite_token)
  expect(response.body).to include("could not approve this")
end

it "hides another wedding's requests" do
  sign_in(organizer)
  other = create(:guest_request)
  post approve_wedding_guest_request_path(wedding, other)
  expect(response).to have_http_status(:not_found)
end

it "shows the pending count on the wedding page" do
  sign_in(organizer)
  create(:guest_request, wedding:)
  get wedding_path(wedding)
  expect(response.body).to include("Requests", ">1<")
end
```

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/models/guest_request_spec.rb spec/requests/guest_requests_spec.rb` → FAIL.
- [ ] **Step 3: Implement** model methods, controller (include `WeddingScoped`; find via `Current.wedding.guest_requests`), views, routes, locale keys (`weddings.guest_requests.*`).
- [ ] **Step 4: Run** → PASS; `bundle exec rspec` all pass.
- [ ] **Step 5: Commit** — `git commit -m "feat: organizers approve or decline guest requests"`

---

### Task 11: Remove per-family links; share the invite link

**Files:**
- Create: `db/migrate/20261201100006_remove_household_links.rb`
- Delete: `app/controllers/weddings/shares_controller.rb`, `spec/requests/shares_spec.rb`
- Modify: `app/models/household.rb` (drop token, `guest_url`, `regenerate_token!`), `config/routes.rb` (drop `mark_shared`, `regenerate_link`), `app/views/weddings/households/{_row,index}.html.erb`, `app/services/guests/filter.rb` (drop `unshared`), `app/services/weddings/exporter.rb` (drop `link_shared_at`), `app/services/whatsapp_link.rb`, `app/javascript/controllers/share_controller.js`, `app/views/weddings/show.html.erb`, `app/views/weddings/rsvp_entries/edit.html.erb` (no-number note), wedding settings view (regenerate invite link, owner only, plus template hint text), `app/controllers/weddings_controller.rb` or a small `Weddings::InviteLinksController#update` for regeneration, `config/environments/*.rb` comments, locales (remove now-unused keys so `i18n-tasks unused` stays clean)
- Test: update `spec/models/household_spec.rb`, `spec/requests/guest_list_spec.rb`, `spec/services/weddings/exporter_spec.rb`, `spec/services/whatsapp_link_spec.rb`, `spec/system/guest_list_spec.rb`; new `spec/requests/invite_links_spec.rb`

**Interfaces:**
- Consumes: `Wedding#invite_url`, `#regenerate_invite_token!` (Task 1).
- Produces:
  - Migration drops `households.token` (and its index) and `households.link_shared_at`.
  - `WhatsappLink.invite(wedding) -> String`: `"https://wa.me/?text=#{url_encode(message)}"`; placeholders `{wedding}`, `{link}` (invite URL); `{household}` is replaced with `""` and the result squished per line; default template `whatsapp.default_template` reworded without the family name (EN + HI).
  - Wedding page, next to the dashboard button: **"Copy invite link"** and **"Share on WhatsApp"** (the `share` Stimulus controller keeps only `copy`; WhatsApp is a plain `link_to ... target: "_blank", rel: "noopener"`). Owners also get **"New invite link"** (`button_to`, `turbo_confirm`: "The old invite link will stop working. Anyone logged in stays logged in."), route `post :regenerate_invite, on: :member` in `resources :weddings` → `regenerate_invite_wedding_path`, `require_owner!`.
  - Guest list: the per-family Send / Copy / Mark shared / New link buttons, the "Shared …" line and the "Not yet shared" filter are gone; the page header gets the same Copy invite link + Share on WhatsApp pair. The row shows the family's login numbers count ("2 login numbers" / "No login numbers").
  - Organizer reply page (`rsvp_entries/edit`): when `household.login_numbers.empty?`, an `alert-warning` "This family has no login numbers. You can reply for them here, or add a phone number to a member."
  - `history` keeps rendering old `token_regenerated` rows.

- [ ] **Step 1: Write failing tests**

```ruby
# spec/services/whatsapp_link_spec.rb
it "shares the invite link without a recipient" do
  wedding = create(:wedding, title: "Asha & Ravi", whatsapp_template: "Join {wedding}: {link} {household}")
  url = WhatsappLink.invite(wedding)
  expect(url).to start_with("https://wa.me/?text=")
  expect(CGI.unescape(url.split("text=").last)).to eq("Join Asha & Ravi: #{wedding.invite_url}")
end

# spec/requests/invite_links_spec.rb
it "lets only owners regenerate the invite link" do
  sign_in(organizer)
  expect { post regenerate_invite_wedding_path(wedding) }.not_to(change { wedding.reload.invite_token })
  sign_in(owner)
  expect { post regenerate_invite_wedding_path(wedding) }.to(change { wedding.reload.invite_token })
end

# spec/requests/guest_list_spec.rb
it "offers the invite link instead of per-family links" do
  sign_in(owner)
  get wedding_households_path(wedding)
  expect(response.body).to include("Copy invite link", wedding.invite_url)
  expect(response.body).not_to include("Mark shared", "/i/")
end

it "has no households.token column" do
  expect(Household.column_names).not_to include("token", "link_shared_at")
end
```

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/services/whatsapp_link_spec.rb spec/requests/invite_links_spec.rb spec/requests/guest_list_spec.rb` → FAIL.
- [ ] **Step 3: Implement** the removals and additions; `grep -rn "guest_url\|link_shared\|\.token\b\|mark_shared\|regenerate_link\|unshared" app config spec lib` must return only `member_invite` matches.
- [ ] **Step 4: Run** → `bundle exec rspec` all pass; `bundle exec i18n-tasks unused` and `missing` clean.
- [ ] **Step 5: Commit** — `git commit -m "feat: one invite link replaces per-family links"`

---

### Task 12: Cleanup, deletion and privacy text

**Files:**
- Create: `app/jobs/guest_cleanup_job.rb`
- Modify: `config/recurring.yml` (production: `guest_cleanup`, `class: GuestCleanupJob`, `queue: default`, `schedule: every day at 4am`), `app/models/wedding.rb#purge_now!`, `app/views/guest/rsvps/_privacy.html.erb` + locales, `app/services/weddings/exporter.rb` (add `guest_requests.csv`: kind, name, phone, note, status, created_at, decided_at — owner export of their own data)
- Test: `spec/jobs/guest_cleanup_job_spec.rb`, `spec/models/wedding_spec.rb` (purge), `spec/services/weddings/exporter_spec.rb`

**Interfaces:**
- Produces:
  - `GuestCleanupJob#perform`: destroys `GuestSession`s with `last_seen_at < 90.days.ago` (push subscriptions cascade), deletes `PhoneLoginCode`s with `expires_at < 1.day.ago`, deletes declined `GuestRequest`s with `decided_at < 30.days.ago`.
  - `purge_now!` deletes `PhoneLoginCode`, `GuestRequest` and `GuestSession` rows for the wedding before households (push subscriptions first, as now).
  - Privacy note mentions login numbers and requests: "Your family's login numbers are seen only by your family and the hosts. If you ask the hosts to add your number, they see your name, number and note."

- [ ] **Step 1: Write failing tests**

```ruby
RSpec.describe GuestCleanupJob do
  it "removes expired sessions, old codes and old declined requests only" do
    old_session = create_guest_session(last_seen_at: 91.days.ago)
    live_session = create_guest_session(last_seen_at: 1.day.ago)
    old_declined = create(:guest_request, status: "declined", decided_at: 31.days.ago)
    recent_declined = create(:guest_request, status: "declined", decided_at: 5.days.ago)
    pending = create(:guest_request)
    described_class.perform_now
    expect(GuestSession.where(id: [ old_session.id, live_session.id ]).pluck(:id)).to eq([ live_session.id ])
    expect(GuestRequest.pluck(:id)).to contain_exactly(recent_declined.id, pending.id)
  end
end

# spec/models/wedding_spec.rb
it "purges guest sessions, codes and requests with the wedding" do
  # build one of each for the wedding, then
  wedding.purge_now!
  expect([ GuestSession.count, PhoneLoginCode.count, GuestRequest.count ]).to eq([ 0, 0, 0 ])
end
```

`create_guest_session` comes from `spec/support/guest_helpers.rb` (Task 6).

- [ ] **Step 2: Run, expect failures** — `bundle exec rspec spec/jobs/guest_cleanup_job_spec.rb spec/models/wedding_spec.rb spec/services/weddings/exporter_spec.rb` → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** → PASS; `bundle exec rspec spec/config` passes (recurring.yml).
- [ ] **Step 5: Commit** — `git commit -m "feat: clean up guest sessions and requests"`

---

### Task 13: End-to-end check

**Files:**
- Create: `spec/system/guest_phone_login_spec.rb`
- Test: whole suite and linters

- [ ] **Step 1: Write the system spec** (rack_test driver like the existing system specs): open the invite link → "Reply / update my family" → enter `98765 43210` → enter the code from `Otp::LogSender.deliveries.last[:code]` → see "Sharma family" → answer "attending" with arrival date → save → see the confirmation → add Sita's number in Login numbers → log out → back on the public page. Second scenario: unknown number → Find your family → type "Raj Sharma" → see `+91 98•••••210` → "Ask to add my number" → waiting page; then the organizer signs in, opens Requests, approves onto Sita; the guest logs in again with that number and lands on the family page. Third: the same flow with `?locale=hi` shows the Hindi login heading.
- [ ] **Step 2: Run it** — `bundle exec rspec spec/system/guest_phone_login_spec.rb` → PASS (fix any gap in the owning task's files).
- [ ] **Step 3: Run every CI check**

```bash
bundle exec rspec && bin/rubocop && bin/brakeman -q --no-pager && bundle exec i18n-tasks missing && bundle exec i18n-tasks unused && bin/rails tailwindcss:build
```

Expected: 0 failures, no offenses, 0 brakeman warnings, no missing/unused keys.
- [ ] **Step 4: Look at it in the browser** — `bin/rails server -p 3000` in the background, open `http://localhost:3000/w/<invite_token>` on mobile width, check Night and Day themes for the invite page, phone form, code form, family page Login numbers section, Find your family results, and the organizer Requests page. The dev code appears in `log/development.log` as `[otp] ... code=`.
- [ ] **Step 5: Commit** — `git commit -m "test: guest phone login end to end"`
