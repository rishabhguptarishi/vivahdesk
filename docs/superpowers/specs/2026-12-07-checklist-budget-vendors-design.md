# Checklist, budget and vendors

Status: approved by the owner, 2026-12-07.

## Why

VivahDesk handles guests well: families, replies, menus, arrivals. But the couple
and their families still plan the wedding itself somewhere else, in notebooks,
WhatsApp groups and spreadsheets. The owner wants VivahDesk to be the one place
for the whole wedding. The first planning pieces are:

- a **checklist**: what needs doing, by when, and by whom;
- a **budget**: what each family planned to spend, what is promised, and what is
  already paid;
- **vendors**: who is booked, for which event, what was agreed, and what is still
  owed.

These three go together. Most money goes to vendors, and many tasks are "book
the X". They share sides, events and the wedding date.

## Goals

- The team (owner, organizers, bride, groom) keeps the wedding's vendors, payments,
  budget and tasks in VivahDesk.
- Every money row and every task carries a **side**: bride's, groom's or both.
  Everyone on the team sees every side. Pages can be filtered by side.
- The budget page answers, per category: how much was planned, how much is
  committed, how much is paid. It flags any category where the committed amount is
  more than the plan.
- The wedding dashboard shows overdue tasks and payments due soon.
- A starter list of common Indian wedding tasks can be added in one click.
- Everything works in English and Hindi.

## Non-goals

- No per-side privacy. Everyone on the team sees all amounts. (The owner chose this.)
- No vendor logins, vendor directory or marketplace.
- No paying vendors through the app, and no GST invoices.
- No phone, push or WhatsApp reminders for tasks or payments. The dashboard is the
  reminder for now.
- No shagun register and no shopping lists. They come in a later piece.
- Ask (questions answered by Claude) does not read vendors, budget or tasks.
- No change history for these records.

## Anti-goals (failure even if it works)

- A guest sees any vendor, amount or task.
- The budget totals disagree with the payments they come from.
- Deleting a vendor quietly erases money that was really paid.
- The starter list floods the checklist with duplicates when clicked twice.

## Approaches

1. **Plain Rails resources per list** (chosen). Vendors, payments, budget lines and
   tasks each get a model, a controller under `Weddings::` and server-rendered pages,
   following events and households. Sums run in SQL.
2. **One generic "list item" engine** shared by all three, with typed JSON fields.
   It looks flexible, but sums, validations and filters on amounts become awkward,
   and each screen ends up special-cased anyway. Rejected.
3. **An embedded spreadsheet-style grid.** Familiar to families who use Excel, but it
   needs a heavy JS grid and does not fit the phone-first pages. Rejected.

The owner gave the choice of method to the builder. Approach 1 matches how the rest
of the app is built.

## Design

### Shared rules

- **Access.** Every controller includes `WeddingScoped`. Any team member may view,
  create, edit and delete. Guests reach none of it.
- **Side.** `side` is one of `Wedding::SIDES` (`bride groom both`), default `both`.
  The labels are the existing `weddings.sides.*` (Bride's side, Groom's side, Both
  sides) and the wedding's custom side labels where the app already uses them.
- **Money.** Whole rupees, stored as `bigint` `*_rupees` columns. Amounts must be
  greater than 0 and at most ₹10,00,00,000. Shown with Indian grouping and the ₹ sign
  (₹1,50,000) in both languages. *(My call: paise are not needed for wedding
  budgets.)*
- **Categories.** One fixed list, used by vendors, payments and the budget: venue,
  catering, decor, photography, makeup, mehendi, music, pandit and rituals, outfits,
  jewellery, invitations, gifts, travel and stay, other. Each has an English and a
  Hindi label. *(My call: a fixed list keeps the budget page comparable; "other"
  covers the rest.)*
- **Navigation.** The wedding page's button grid gains Checklist, Budget and Vendors.
- **Events.** Deleting an event clears the link on any vendor, payment or task that
  points at it. Nothing else is deleted.

### Vendors

Fields:
- name (required)
- category (required)
- contact person
- phone (normalised like other phones)
- notes
- side
- status: `considering` (default), `booked` or `dropped`
- agreed amount (optional)
- events served (many-to-many with events)
- files: quote, contract and so on. PDF, JPEG, PNG or WebP, up to 10 MB each and 10
  per vendor. *(My call, matching the cover image limits.)*

Pages:
- **Index:** vendors grouped by category, with a filter by status and by side. Each
  row shows the name, status, side, agreed amount, paid so far and balance.
- **Show:** the vendor's details, events, files, and its payments with "Add payment".
- **New / edit** form.

Calculations:
- Balance = agreed amount − paid payments for that vendor. A negative balance shows
  as "overpaid".

Deleting:
- A vendor that has payments cannot be deleted. The page says to mark it dropped
  instead, which keeps any advance that was paid. A vendor without payments can be
  deleted after a confirmation.

### Payments

Fields:
- amount (required)
- what it's for (a short label, required, e.g. "Advance", "Lehenga")
- category (required). A payment linked to a vendor always has the vendor's
  category: the field is hidden, and editing the vendor's category updates its
  payments.
- side (defaults to the vendor's side; may differ, since families often split a
  vendor, e.g. the groom's side pays half the decorator)
- vendor (optional)
- event (optional)
- due date (optional)
- paid on (empty means still owed)
- notes

Pages:
- Payments are created and edited from the vendor page, or from the budget page for
  payments with no vendor (jewellery, outfits).
- "Mark paid" is one button that sets paid on to today, in the wedding's time zone.
- A payment must have a due date or a paid on date.

### Budget

Budget lines:
- A budget line is: category + side + planned amount.
- At most one line per category and side.
- Lines are edited in place on the budget page.

The budget page, for each category and for the totals:
- **Planned:** the sum of budget lines.
- **Committed:**
  - every payment, due or paid, whatever its vendor. This covers advances to
    dropped vendors and payments with no vendor;
  - plus, for each booked vendor whose agreed amount is more than the sum of all
    its payments, that remainder, counted on the vendor's side.
  - So a booked vendor's committed amount is the larger of its agreed amount and
    all its payments, and every rupee sits in exactly one category and one side.
- **Paid:** the sum of payments with a paid on date.
- A category with no budget line shows planned as "—" and is never flagged.
  Otherwise it is flagged when committed is more than planned.
- Clearing a planned amount removes that budget line.

Filters:
- The page can be filtered by side: all (default), bride's, groom's, or both.
  The filter matches the side exactly: "Bride's side" shows only rows marked
  bride, not shared ones. It applies to planned, committed and paid alike. The same
  rule applies to the vendor and checklist filters. *(My call: exact matching
  keeps the totals adding up across the three filters.)*

Below the table:
- **Due soon:** unpaid payments due in the next 14 days, and overdue ones, oldest
  first.

### Checklist

Fields:
- title (required)
- notes
- due date (optional)
- side
- event (optional)
- vendor (optional)
- assignee: either a team member or a typed name such as "Mama ji", or nobody
- done at and done by

Rules:
- The assignee is stored as an optional membership plus a name. When a team member
  is picked, their name is copied in at that moment. If the member is later removed
  from the wedding, the link is cleared and the name stays.
- "Mine" means tasks linked to the current person's membership.

The page:
- **Filters:** open (default), mine, done, overdue, and by side.
- **Order:** open tasks by due date, with undated ones last.
- **Done:** a tick marks a task done. Unticking it reopens the task.
- **Overdue:** a past due date on an open task is shown as overdue.

**Starter list.** An "Add starter list" button adds about 40 common Indian wedding
tasks, each with a stable template key, a category-appropriate side (mostly
`both`), and a due date counted back from the wedding's start date (for example
"Book the venue" 9 months before, "Mehendi artist" 3 months before, "Confirm
pandit and muhurat" 2 months before, "Final headcount to caterer" 1 week before).
- A date that would already be in the past becomes today.
- Matching is by template key only, so a renamed or completed starter task still
  counts as present.
- Clicking again adds only the tasks whose template key is not on any task the
  wedding has now, so nothing is duplicated. A task someone deleted comes back.
  *(My call: re-adding on an explicit click is expected.)*
- The titles are added in the language of the person who clicked. *(My call.)*

### Dashboard

A new **Planning** section on the wedding dashboard shows:
- the number of open tasks;
- overdue tasks (up to 5), each linking to the checklist;
- unpaid payments that are overdue or due in the next 14 days (up to 5), with amount,
  vendor or label, side and date, linking to the budget page.
- An empty state with links to the three pages when nothing exists yet.

### Export and delete

- The wedding export (the existing `Weddings::Exporter`) adds `vendors.csv`, `vendor_events.csv`, `payments.csv`,
  `budget_lines.csv` and `checklist_tasks.csv`, and the vendor files under `vendor_files/`. Everything is included, dropped
  vendors and all payments too.
- `Wedding#purge_now!` deletes the new rows in foreign-key order, and the vendor
  files go with the other stored blobs.

### Language

- Every label, category, starter task and message has English and Hindi text.
- `i18n-tasks normalize` is never run.

## Left to the builder

- Table and column names, indexes and constraints. Use database check constraints
  for sides, statuses, categories and positive amounts, as existing tables do.
- The exact wording of the ~40 starter tasks and their offsets, within the examples
  above.
- Page layout, within the existing Noir Aurora styles and the phone-first layout.
