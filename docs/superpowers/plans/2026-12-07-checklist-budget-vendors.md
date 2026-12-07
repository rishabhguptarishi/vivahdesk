# Checklist, Budget and Vendors Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the wedding team keep vendors, payments, a budget and a task checklist in VivahDesk, every row tagged by side, with a planning summary on the dashboard.

**Architecture:** Four new tables (`vendors` + `vendor_events`, `payments`, `budget_lines`, `checklist_tasks`) with models in `app/models`, the budget arithmetic in one service (`Planning::Budget`), the starter list in another (`Planning::StarterList`), and server-rendered pages under `Weddings::` controllers that include `WeddingScoped`, following events and households.

**Tech Stack:** Rails 8.1, PostgreSQL 17, Hotwire (Turbo, Stimulus via importmap), Tailwind v4 "Noir Aurora" classes already in the app, Active Storage, RSpec + FactoryBot + Nokogiri request specs.

**Spec:** `docs/superpowers/specs/2026-12-07-checklist-budget-vendors-design.md`

## Global Constraints

- Every controller is `Weddings::*Controller` with `include WeddingScoped`. Every record is found through `Current.wedding` (e.g. `Current.wedding.vendors.find(params[:id])`), so another wedding's ids 404. All four roles (`owner organizer bride groom`) get full access. Nothing is reachable from `/w/:invite_token`.
- `side` columns: string, `null: false`, default `"both"`, check constraint `side IN ('bride','groom','both')`, model `enum :side, Wedding::SIDES.index_with(&:itself), default: "both", validate: true`. Show it with `t("weddings.sides.#{side}")`.
- Money: `bigint` columns named `*_rupees`. Each amount must be an integer > 0 and ≤ 1_000_000_000 (model validation and a DB check constraint). Show amounts only through `rupees(amount)` (Task 1). Example: `rupees(150000) == "₹1,50,000"`.
- Categories: `Planning::CATEGORIES = %w[venue catering decor photography makeup mehendi music pandit outfits jewellery invitations gifts travel other]`. Labels are `planning.categories.<key>` in en and hi: "pandit" is "Pandit and rituals", "travel" is "Travel and stay".
- Status/category/side strings get DB check constraints, matching the existing `*_check` naming (e.g. `vendors_status_check`).
- Foreign keys: every `event_id` uses `on_delete: :nullify`. `checklist_tasks.membership_id`, `checklist_tasks.vendor_id` and `checklist_tasks.done_by_id` use `on_delete: :nullify`. `vendor_events` uses `on_delete: :cascade` on both sides.
- Every new UI string has an English and a Hindi entry in `config/locales/en.yml` and `config/locales/hi.yml`. Dynamic key families get added to `ignore_unused` in `config/i18n-tasks.yml`. `spec/i18n_spec.rb` must pass. Never run `i18n-tasks normalize`.
- Dates that mean "today" use the wedding's zone: `Time.current.in_time_zone(Current.wedding.time_zone).to_date`.
- Commit messages are one line, conventional prefix (`feat:`, `fix:`, `docs:`), with no Co-Authored-By trailer and no mention of Claude.
- Run specs with `bundle exec rspec <path>`. The dev Postgres runs on port 5433. Run `bin/rubocop` on changed files before each commit.

## Review Focus

1. A payment whose side differs from its vendor's (groom pays half the decorator): the bride, groom and both filtered totals must add up to the unfiltered totals, for planned, committed and paid. → Task 3 spec "side totals add up".
2. A vendor's category is edited after payments exist: those payments move to the new category, so the budget doesn't show them under the old one. → Task 2 spec.
3. "Add starter list" is clicked twice, or two people click it at once: no duplicate tasks. → Task 4 unique index plus spec.
4. An event is deleted while vendors, payments and tasks point at it: all of them survive with the event link cleared. → Task 9 spec.
5. A team member is removed while tasks are assigned to them: the tasks keep the name and drop the link. → Task 4 spec.

---

### Task 1: Vendors model, categories and rupee formatting

**Files:**
- Create: `db/migrate/20261207100001_create_vendors.rb`, `app/models/vendor.rb`, `app/models/vendor_event.rb`, `app/models/planning.rb`, `app/helpers/money_helper.rb`, `spec/models/vendor_spec.rb`, `spec/helpers/money_helper_spec.rb`, `spec/factories/vendors.rb`
- Modify: `app/models/wedding.rb` (`has_many :vendors`), `app/models/event.rb` (`has_many :vendor_events`), `config/locales/en.yml`, `config/locales/hi.yml`, `config/i18n-tasks.yml`

**Interfaces:**
- Produces:
  - `Planning::CATEGORIES`, `Planning::MAX_RUPEES = 1_000_000_000`
  - `Vendor::STATUSES = %w[considering booked dropped]`
  - `Vendor` fields: `wedding`, `name` (≤100), `category`, `contact_name` (≤100), `phone` (via `NormalizesPhone`), `notes` (≤2000), `side`, `status` (default `considering`), `agreed_rupees` (nullable), `has_many :vendor_events`, `has_many :events, through: :vendor_events`, `has_many_attached :files`
  - `Vendor::FILE_TYPES = %w[application/pdf image/jpeg image/png image/webp]`, `FILE_MAX_SIZE = 10.megabytes`, `MAX_FILES = 10`
  - `MoneyHelper#rupees(amount) -> String`
  - `Wedding#vendors` (`dependent: :destroy`)
  - Factory `:vendor`, with defaults `wedding`, sequence name, `category "catering"`.

- [ ] **Step 1: Write the failing tests**

```ruby
# spec/helpers/money_helper_spec.rb
RSpec.describe MoneyHelper, type: :helper do
  it "groups in the Indian way" do
    expect(helper.rupees(0)).to eq("₹0")
    expect(helper.rupees(999)).to eq("₹999")
    expect(helper.rupees(1000)).to eq("₹1,000")
    expect(helper.rupees(150000)).to eq("₹1,50,000")
    expect(helper.rupees(12345678)).to eq("₹1,23,45,678")
    expect(helper.rupees(-20000)).to eq("-₹20,000")
  end
end

# spec/models/vendor_spec.rb (key examples)
it "requires a name and a known category, status and side"
it "rejects an agreed amount of 0, a negative or above Planning::MAX_RUPEES"
it "allows no agreed amount"
it "normalises the phone to E.164" # "98765 43210" -> "+919876543210"
it "rejects a file that is not PDF/JPEG/PNG/WebP, over 10 MB, or an 11th file"
it "links events of its own wedding only" # an event from another wedding is invalid
```

- [ ] **Step 2: Run** `bundle exec rspec spec/models/vendor_spec.rb spec/helpers/money_helper_spec.rb`. Expected: FAIL (uninitialized constant).
- [ ] **Step 3: Write the migration, the models and the helper.**
  - Migration:
    - `vendors`: `wedding` (FK, not null), `name` limit 100 not null, `category` not null, `contact_name` limit 100, `phone`, `notes` text, `side`, `status` not null default `considering`, `agreed_rupees` bigint, timestamps.
    - Check constraints for category, status, side, and `agreed_rupees IS NULL OR agreed_rupees BETWEEN 1 AND 1000000000`.
    - Index on `[wedding_id, category]`.
    - `vendor_events`: `vendor_id` and `event_id`, both not null, FK cascade, unique index on `[vendor_id, event_id]`.
  - Labels: add `planning.categories.*` and `planning.statuses.*` in en and hi, and both patterns to `ignore_unused`.
- [ ] **Step 4: Run** the same specs. Expected: PASS. Then `bin/rails db:migrate` and `git checkout -- db/schema.rb` if only the constraint formatting changed. Otherwise keep the new tables in schema.rb.
- [ ] **Step 5: Commit** `feat: vendors with categories, status and files`

### Task 2: Payments model

**Files:**
- Create: `db/migrate/20261207100002_create_payments.rb`, `app/models/payment.rb`, `spec/models/payment_spec.rb`, `spec/factories/payments.rb`
- Modify: `app/models/vendor.rb`, `app/models/wedding.rb`

**Interfaces:**
- Consumes: `Vendor`, `Planning::CATEGORIES`, `Planning::MAX_RUPEES`
- Produces:
  - `Payment` fields: `wedding`, `vendor` (optional), `event` (optional), `label` (≤100, required), `category`, `side`, `amount_rupees`, `due_on`, `paid_on`, `notes`
  - Scopes: `Payment.paid` (`paid_on` not null), `Payment.unpaid`
  - `Payment#mark_paid!(on:)`
  - `Vendor has_many :payments, dependent: :restrict_with_error`
  - `Wedding has_many :payments`
  - Factory `:payment` (amount 10_000, `due_on` 2027-01-15, label "Advance")

- [ ] **Step 1: Write the failing tests**

```ruby
it "takes the vendor's category, ignoring what was given" do
  vendor = create(:vendor, category: "decor")
  payment = create(:payment, wedding: vendor.wedding, vendor: vendor, category: "catering")
  expect(payment.category).to eq("decor")
end
it "moves its payments when the vendor's category changes" do
  vendor = create(:vendor, category: "decor")
  payment = create(:payment, wedding: vendor.wedding, vendor: vendor)
  vendor.update!(category: "venue")
  expect(payment.reload.category).to eq("venue")
end
it "keeps a side different from its vendor's"           # vendor bride, payment groom stays groom
it "needs a due date or a paid date"
it "rejects an amount of 0 or above the maximum"
it "rejects a vendor or event from another wedding"
it "stops a vendor with payments from being deleted" do
  vendor = create(:vendor); create(:payment, wedding: vendor.wedding, vendor: vendor)
  expect(vendor.destroy).to be(false)
  expect(vendor.errors[:base]).to be_present
end
it "marks paid on the given date" # mark_paid!(on: Date.new(2027,1,3)) -> paid_on == that date
```

- [ ] **Step 2: Run** `bundle exec rspec spec/models/payment_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Migration:
    - `payments`: `wedding` FK not null; `vendor` FK; `event` FK `on_delete: :nullify`; `label` limit 100 not null; `category` not null; `side`; `amount_rupees` bigint not null; `due_on` date; `paid_on` date; `notes` text; timestamps.
    - Checks: category, side, the amount range, and `due_on IS NOT NULL OR paid_on IS NOT NULL`.
    - Indexes on `[wedding_id, paid_on]` and `[vendor_id]`.
  - `Payment` copies the category in `before_validation` when a vendor is present.
  - `Vendor` gets `after_update_commit` → `payments.update_all(category:)` when the category changed. Prefer `after_update`, inside the same transaction.
- [ ] **Step 4: Run** the spec. Expected: PASS.
- [ ] **Step 5: Commit** `feat: payments linked to vendors, events and sides`

### Task 3: Budget lines and the budget arithmetic

**Files:**
- Create: `db/migrate/20261207100003_create_budget_lines.rb`, `app/models/budget_line.rb`, `app/services/planning/budget.rb`, `spec/services/planning/budget_spec.rb`, `spec/models/budget_line_spec.rb`, `spec/factories/budget_lines.rb`
- Modify: `app/models/wedding.rb`

**Interfaces:**
- Consumes: `Vendor`, `Payment`
- Produces:
  - `BudgetLine`: `wedding`, `category`, `side`, `planned_rupees`. Unique on `[wedding_id, category, side]`.
  - `Planning::Budget.new(wedding, side: nil)`, where `side` is `nil` (all) or `"bride"`, `"groom"` or `"both"`.
    - `#rows -> Array<Planning::Budget::Row>`, with `Row = Data.define(:category, :planned, :committed, :paid)` (`planned` is nil when the category has no line), plus `Row#over?`.
    - Rows follow `Planning::CATEGORIES` order and include only categories with a line, a payment or a booked-vendor remainder.
    - `#totals -> Row` (category nil; planned is the sum of non-nil planned, or nil if none).
    - `#due_soon(today:, within: 14) -> Payment relation`: unpaid, `due_on <= today + within`, side filtered, `order(:due_on, :id)`, `includes(:vendor)`.
  - `Wedding has_many :budget_lines, :payments` (if not already).

- [ ] **Step 1: Write the failing tests** (`spec/services/planning/budget_spec.rb`)

```ruby
let(:wedding) { create(:wedding) }

it "sums planned, committed and paid per category" do
  create(:budget_line, wedding:, category: "decor", side: "bride", planned_rupees: 300_000)
  decor = create(:vendor, wedding:, category: "decor", side: "bride", status: "booked", agreed_rupees: 340_000)
  create(:payment, wedding:, vendor: decor, amount_rupees: 100_000, paid_on: Date.new(2027, 1, 1))
  row = Planning::Budget.new(wedding).rows.find { _1.category == "decor" }
  expect([row.planned, row.committed, row.paid]).to eq([300_000, 340_000, 100_000])
  expect(row.over?).to be(true)
end

it "counts payments above the agreed amount" # booked agreed 50_000, payments 60_000 (one due) -> committed 60_000
it "counts a dropped vendor's advance but not its agreed amount" # dropped agreed 80_000, paid 20_000 -> committed 20_000
it "ignores a considering vendor's agreed amount"
it "counts payments with no vendor"                  # outfits 45_000 due -> committed 45_000, paid 0
it "puts the vendor remainder on the vendor's side and each payment on its own side" do
  v = create(:vendor, wedding:, category: "decor", side: "bride", status: "booked", agreed_rupees: 200_000)
  create(:payment, wedding:, vendor: v, side: "groom", amount_rupees: 100_000, paid_on: Date.new(2027, 1, 1))
  expect(Planning::Budget.new(wedding, side: "bride").totals.committed).to eq(100_000)
  expect(Planning::Budget.new(wedding, side: "groom").totals.committed).to eq(100_000)
  expect(Planning::Budget.new(wedding, side: "groom").totals.paid).to eq(100_000)
end
it "side totals add up" do
  # mixed fixture across all three sides; for planned, committed, paid:
  # %w[bride groom both].sum { Budget.new(wedding, side: _1).totals.x } == Budget.new(wedding).totals.x
end
it "shows planned as nil and never over without a line"
it "ignores other weddings' rows"
it "lists unpaid payments due within 14 days or overdue, oldest first, filtered by side"
```

- [ ] **Step 2: Run** `bundle exec rspec spec/services/planning/budget_spec.rb spec/models/budget_line_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Migration: `budget_lines`, with category and side checks, the amount check, and a unique index.
  - `Planning::Budget` runs grouped SQL sums:
    - planned: `budget_lines` grouped by category;
    - payments: all payments grouped by category for committed, and paid ones grouped by category for paid;
    - remainder: booked vendors with `agreed_rupees` greater than the sum of their payments (all sides), grouped by the vendor's category. Use a `LEFT JOIN` subquery on `payments` grouped by `vendor_id`.
  - Every part is filtered by its own row's `side` when `side` is given.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: budget lines and planned, committed and paid totals`

### Task 4: Checklist tasks and the starter list

**Files:**
- Create: `db/migrate/20261207100004_create_checklist_tasks.rb`, `app/models/checklist_task.rb`, `app/services/planning/starter_list.rb`, `spec/models/checklist_task_spec.rb`, `spec/services/planning/starter_list_spec.rb`, `spec/factories/checklist_tasks.rb`
- Modify: `app/models/wedding.rb`, `config/locales/en.yml`, `config/locales/hi.yml`, `config/i18n-tasks.yml`

**Interfaces:**
- Consumes: `Vendor`, `Membership`
- Produces:
  - `ChecklistTask` fields: `wedding`, `title` (≤200, required), `notes`, `due_on`, `side`, `event` (optional), `vendor` (optional), `membership` (optional), `assignee_name` (≤100), `template_key`, `done_at`, `done_by` (User, optional)
  - `#assign(membership_or_nil, name)`: a membership copies `membership.user.name` into `assignee_name`
  - `#done?`, `#toggle!(by:)`, `#overdue?(today)`
  - Scopes `open`, `done`, `ordered` (open by `due_on` with nulls last, then id)
  - `Planning::StarterList::TASKS`: an array of `[key, days_before, side]` with about 40 entries
  - `Planning::StarterList.call(wedding, today:, locale:) -> Integer` (the number added)

- [ ] **Step 1: Write the failing tests**

```ruby
# starter_list_spec
it "adds every starter task once, with dates counted back from the wedding start" do
  wedding = create(:wedding, starts_on: Date.new(2027, 12, 12), ends_on: Date.new(2027, 12, 14))
  added = Planning::StarterList.call(wedding, today: Date.new(2027, 1, 1), locale: :en)
  expect(added).to eq(Planning::StarterList::TASKS.size)
  key, days, _side = Planning::StarterList::TASKS.first
  expect(wedding.checklist_tasks.find_by(template_key: key).due_on).to eq(Date.new(2027, 12, 12) - days)
end
it "moves dates already past to today"
it "adds nothing the second time, even after a rename or tick" # returns 0
it "brings back a deleted starter task"
it "writes titles in the given locale"                         # :hi -> title == I18n.t("planning.starter_tasks.#{key}", locale: :hi)
it "never duplicates under a race" # unique index [wedding_id, template_key] WHERE template_key IS NOT NULL; insert_all with unique_by / on conflict do nothing

# checklist_task_spec
it "copies a team member's name when assigned"
it "keeps the name and drops the link when the member is removed" do
  task = create(:checklist_task); membership = create(:membership, wedding: task.wedding)
  task.assign(membership, nil); task.save!
  membership.destroy!
  expect(task.reload.membership_id).to be_nil
  expect(task.assignee_name).to eq(membership.user.name)
end
it "toggles done and back, recording who"
it "orders open tasks by due date with undated last"
it "rejects an event, vendor or membership from another wedding"
```

- [ ] **Step 2: Run** `bundle exec rspec spec/models/checklist_task_spec.rb spec/services/planning/starter_list_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Migration: FKs as in Global Constraints (`membership_id` and `done_by_id` → users, both `on_delete: :nullify`), plus the partial unique index.
  - Insert with `insert_all` and `unique_by:` that index, so a race adds nothing twice.
  - Starter titles live at `planning.starter_tasks.<key>` in en and hi. Keys and offsets are left to you, around 40 of them. Include the spec's examples:
    - `book_venue`: 270 days
    - `book_mehendi_artist`: 90 days
    - `confirm_pandit_muhurat`: 60 days
    - `final_headcount_caterer`: 7 days
  - Add `planning.starter_tasks.*` to `ignore_unused`.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: checklist tasks and the starter list`

### Task 5: Vendor pages

**Files:**
- Create: `app/controllers/weddings/vendors_controller.rb`, `app/views/weddings/vendors/{index,show,new,edit,_form}.html.erb`, `app/controllers/concerns/side_filter.rb`, `spec/requests/vendors_spec.rb`
- Modify: `config/routes.rb` (`resources :vendors` inside the `scope module: :weddings` block), `app/views/weddings/show.html.erb` (add Checklist, Budget and Vendors buttons to the grid), locales

**Interfaces:**
- Consumes: `Vendor`, `Payment`, `rupees`
- Produces:
  - `SideFilter` concern: `side_filter -> String|nil` (`params[:side]` when it is in `Wedding::SIDES.map(&:to_s)`, otherwise nil), and a `shared/_side_filter` partial with links for all / bride / groom / both that keep other params.
  - Routes `wedding_vendors_path`, `wedding_vendor_path`.

- [ ] **Step 1: Write the failing request specs.**
  - Run the main ones for each role in `%w[owner organizer bride groom]`:
    - creates a vendor with events and a file;
    - edits it;
    - deletes a vendor that has no payments.
  - "refuses to delete a vendor with payments and says to mark it dropped": status 302 back to show, flash alert, vendor still there.
  - "index groups by category and filters by status and side". Check with Nokogiri.
  - "index shows agreed, paid and balance per vendor, with overpaid": agreed 50_000, paid 60_000 → "Overpaid ₹10,000".
  - "404s for a vendor of another wedding".
  - "is not reachable signed out": redirect to login.
- [ ] **Step 2: Run** `bundle exec rspec spec/requests/vendors_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** the controller (strong params, plus `event_ids: []` and `files: []`), the views, the routes, the three hub buttons and the en/hi strings. The show page lists the vendor's payments and links "Add payment" to `new_wedding_payment_path(Current.wedding, vendor_id: vendor.id)`. Add the payments routes (Task 6's route line) in this task so the helper exists; Task 6 adds the controller. Phone-first layout, using `card`, `list-card`, `btn`, `badge`, as the events pages do.
- [ ] **Step 4: Run.** Expected: PASS. Also `bundle exec rspec spec/i18n_spec.rb`.
- [ ] **Step 5: Commit** `feat: vendor pages`

### Task 6: Payments and the budget page

**Files:**
- Create: `app/controllers/weddings/payments_controller.rb`, `app/controllers/weddings/budgets_controller.rb`, `app/views/weddings/payments/{new,edit,_form}.html.erb`, `app/views/weddings/budgets/show.html.erb`, `spec/requests/payments_spec.rb`, `spec/requests/budgets_spec.rb`
- Modify: `config/routes.rb`, locales

**Interfaces:**
- Consumes: `Planning::Budget`, `SideFilter`, `BudgetLine`, `Payment#mark_paid!`
- Produces routes:
  - `resources :payments, except: %i[index show] { post :mark_paid, on: :member }`
  - `resource :budget, only: %i[show update]`

- [ ] **Step 1: Write the failing specs.**
  - Payments:
    - "new with vendor_id pre-fills side and hides category";
    - "creates a payment with no vendor (jewellery)";
    - "mark_paid sets paid_on to today in the wedding zone": use `travel_to Time.utc(2027,1,14,20,0)` with Asia/Kolkata, so it's 15 Jan;
    - "after saving, redirects to the vendor when there is one, otherwise to the budget";
    - "rejects a payment with neither date": 422.
  - Budget:
    - "PATCH budget with category, side and planned creates a line, updates it, and a blank planned removes it";
    - "shows rows, totals and the over flag";
    - "filters by side";
    - "lists payments due soon with a Mark paid button";
    - "shows — for a category with no line".
- [ ] **Step 2: Run** `bundle exec rspec spec/requests/payments_spec.rb spec/requests/budgets_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The budget page shows a table of category, planned, committed and paid.
  - Each row's planned cell is a small inline form: `PATCH budget` with `budget_line[category]`, `budget_line[side]` and `budget_line[planned_rupees]`.
    - With no side filter, the form writes the `both` line.
    - With a filter, it writes that side's line.
  - Then the totals row, "Due soon", and "Add payment" for payments with no vendor.
- [ ] **Step 4: Run.** Expected: PASS, plus `spec/i18n_spec.rb`.
- [ ] **Step 5: Commit** `feat: payments and the budget page`

### Task 7: Checklist pages

**Files:**
- Create: `app/controllers/weddings/checklist_tasks_controller.rb`, `app/views/weddings/checklist_tasks/{index,new,edit,_form,_task}.html.erb`, `spec/requests/checklist_spec.rb`
- Modify: `config/routes.rb` (`resources :checklist_tasks, path: "checklist", except: :show { post :toggle, on: :member; post :starter, on: :collection }`), locales

**Interfaces:**
- Consumes: `ChecklistTask`, `Planning::StarterList`, `SideFilter`

- [ ] **Step 1: Write the failing request specs.**
  - "creates a task assigned to a team member, and one to a typed name": the form has a select of the wedding's memberships plus a text field. If a member is picked, the text is ignored.
  - "filters: open (default), mine, done, overdue, side".
  - "toggle marks done and reopens".
  - "starter adds the list once and flashes how many were added": the second click says none were added.
  - "starter titles follow the clicker's locale".
  - "404 for another wedding's task".
- [ ] **Step 2: Run** `bundle exec rspec spec/requests/checklist_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Show overdue tasks with a badge.
  - Toggle is a `button_to` that redirects back with the same filters.
- [ ] **Step 4: Run.** Expected: PASS, plus `spec/i18n_spec.rb`.
- [ ] **Step 5: Commit** `feat: checklist pages with filters and the starter list`

### Task 8: Planning on the dashboard

**Files:**
- Modify: `app/controllers/weddings/dashboards_controller.rb`, `app/views/weddings/dashboards/show.html.erb`, `spec/requests/dashboard_spec.rb`, locales

- [ ] **Step 1: Write the failing specs.**
  - "shows the open task count, up to 5 overdue tasks and up to 5 payments overdue or due within 14 days, with links".
  - "shows an empty state with links to checklist, budget and vendors when there are none".
- [ ] **Step 2: Run** `bundle exec rspec spec/requests/dashboard_spec.rb`. Expected: FAIL.
- [ ] **Step 3: Implement.** Add a "Planning" section after the headcount. Use `Planning::Budget.new(wedding).due_soon(today:).limit(5)` and `checklist_tasks.open.where(due_on: ...today).ordered.limit(5)`.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: planning summary on the wedding dashboard`

### Task 9: Export, purge and event deletion

**Files:**
- Modify: `app/services/weddings/exporter.rb`, `app/models/wedding.rb` (`purge_now!`, `stored_blobs`), `spec/services/weddings/exporter_spec.rb`, `spec/models/wedding_spec.rb`, `spec/models/event_spec.rb`

- [ ] **Step 1: Write the failing specs.**
  - Exporter:
    - adds `vendors.csv`, `vendor_events.csv`, `payments.csv`, `budget_lines.csv` and `checklist_tasks.csv`, with every column, dropped vendors included;
    - adds each vendor file as `vendor_files/<vendor_id>-<filename>`.
  - Purge: "purge_now! removes vendors, vendor events, payments, budget lines and tasks, and enqueues purges for vendor files". Extend the existing purge example.
  - Event: "deleting an event keeps linked vendors, payments and tasks and clears the link".
- [ ] **Step 2: Run** `bundle exec rspec spec/services/weddings/exporter_spec.rb spec/models/wedding_spec.rb spec/models/event_spec.rb`. Expected: FAIL on the new examples.
- [ ] **Step 3: Implement.**
  - In `purge_now!`, delete in this order before `MenuItem`/`Event`: `ChecklistTask`, `Payment`, `VendorEvent`, `BudgetLine`, `Vendor`.
  - `stored_blobs` also includes attachments with `record_type: "Vendor"` and the wedding's vendor ids.
  - The CSVs go through the existing `csv` guard.
- [ ] **Step 4: Run** the full suite: `bundle exec rspec`. Expected: all green. Then `bin/rubocop` and `bin/brakeman -q --no-pager`.
- [ ] **Step 5: Commit** `feat: export and purge vendors, payments, budget and tasks`
