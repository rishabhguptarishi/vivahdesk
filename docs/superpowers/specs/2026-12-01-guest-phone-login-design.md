# Guest phone login and the public invite link

Status: draft for owner approval, 2026-12-01.

## Why

The app currently gives every family its own secret link (`/i/:token`), so the
organizer would have to send one link per family, and anyone a link is forwarded to can see and change that
family's reply, including phone numbers. Indian wedding invites are shared in big
family WhatsApp groups and forwarded freely.

The owner wants one link for the whole wedding, posted once in the family group.
Anyone can see the public details from it. To reply, a guest logs in with a one-time
code sent to their mobile, and only numbers the organizer (or the family) has added
can manage a family.

## Goals

- One public invite link per wedding that shows only public details: couple, dates,
  events, venues, maps, dress codes, menus.
- Guests log in with a one-time code by WhatsApp, with SMS as a fallback, sent through
  MSG91.
- A family's **login numbers** are the phone numbers on its members. Organizers set
  them when adding the family; a logged-in family member can add and remove them.
- Once logged in, a guest manages their own family exactly as on today's guest page:
  coming or not, members, travel, food, reminders.
- A verified number that is on no family can find its family by name, see that
  family's login numbers partly hidden, ask for a number change, or ask to join.
- Organizers approve or decline those requests.

## Non-goals

- Organizer login stays email codes. Phone login for organizers is a later change.
- No message to a requester when their request is approved; they simply log in again.
- No guest-to-guest visibility: a guest never sees another family's details.

## Anti-goals (failure even if it works)

- The public link or the lookup becomes a way to collect relatives' names and numbers.
- Elders get stuck: a flow that needs more than "number, code, done" for a known number.
- A forwarded link lets someone change a family's reply without owning one of its numbers.

## Approaches considered

1. **MSG91 for both WhatsApp and SMS (chosen by the owner).** One Indian provider and
   one bill, and it helps with DLT. Built behind a sender interface so it can be
   swapped later.
2. Twilio for both: easy API, but more expensive in India and DLT is still needed.
3. Separate WhatsApp and SMS providers: best of each, but two accounts and two bills.

## Design

### Public invite page

- New route `GET /w/:invite_token`. `invite_token` is a new random, unguessable value
  on `weddings`, generated on create and regenerable by owners. The existing `slug` is
  not used because it is guessable.
- Shows the hero, event stories, "Add all to calendar" and a primary button,
  **"Reply / update my family"**, which starts login. No guest names, numbers or counts.
- Same private headers and rate limits as today's guest pages: noindex and no-referrer.
- Organizers copy the link from the wedding page. *(Builder: a "Copy invite link" and
  "Share on WhatsApp" pair next to the dashboard button.)*

### Guest login

1. The guest enters their mobile number. Indian numbers can be typed without +91;
   numbers are stored in E.164 by the existing `PhoneNumber` normaliser.
2. **A code is always sent, whether or not the number is on a family.** The page
   never says whether a number is invited before the code is verified, so the form
   cannot be used to check numbers. It costs one message per unknown attempt; rate
   limits keep that bounded.
3. The code goes by WhatsApp by default. The code screen offers **"Send by SMS
   instead"**.
4. Code rules mirror organizer `LoginCode`: 6 digits, 10 minutes, single use, 5 wrong
   tries per code, 3 codes per number per 10 minutes, any of the 3 newest accepted,
   stored only as a salted digest. Add per-IP limits on sending: 10 an hour per wedding
   link *(builder may tune)*.
5. After the code is verified:
   - **The number is a login number on a family in this wedding:** the guest gets a
     guest session and lands on their family page.
   - **The number is on more than one family in this wedding** (old data only; see
     uniqueness below): the guest picks which family to open.
   - **The number is on no family:** go to "Find your family".

### Guest sessions

- New `guest_sessions` table: `wedding_id`, `household_id`, `phone`, `user_agent`,
  `ip_address`, `last_seen_at`. A signed, httponly, SameSite=Lax cookie holds the id,
  one per wedding (the cookie name includes the wedding id).
- Lasts 90 days from last use *(my call)*.
- **Checked on every request:** if the phone is no longer a login number on that
  household, or the household or wedding is discarded, the session ends and the guest
  is sent back to login.
- "Log out" on the family page ends the session.

### Login numbers

- A family's login numbers are the `phone` values of its kept members (`guests.phone`).
  The old `households.phone` counts too, so existing data keeps working. *(Builder:
  when an organizer edits a family, they set numbers on members, as today.)*
- **Unique per wedding:** a number can be on only one family in a wedding.
  Organizer and guest edits that would break this fail with a clear message naming the
  member it is already on, without naming the other family to a guest.
- The family page gets a **Login numbers** section listing each number with the
  member's name. A logged-in guest can:
  - add a number to an existing member, or add a new member with a number;
  - remove a number from a member, as long as at least one login number stays.
- Every add and remove is recorded in the existing `rsvp_changes` history with the
  actor "family (+91 98•••••321)".

### Find your family (verified number on no family)

1. The guest types their own name.
2. Match against kept members of this wedding: case-insensitive, ignoring extra
   spaces. A family matches when a member's full name equals the typed name, or the
   typed first name and last name both appear in a member's name *(builder may improve
   matching; it must never return more than 3 families)*.
3. For each match, show the family name and its login numbers **masked**: country code,
   first 2 digits and last 3, e.g. `+91 98•••••321`. Member names other than the
   matched one are not shown.
4. On each family the guest can:
   - "One of these is my family's number": back to login.
   - **"Ask to add my number to this family"**: creates a *number change* request
     with their verified number, their name and an optional note.
5. If nothing matches, or the right family isn't shown: **"I'm not on the list, ask to
   join"** creates a *join* request with their verified number, name and an optional
   note ("Ravi's college friend").
6. Lookups are limited to 5 per verified number per hour, and only after a verified
   code, so names and numbers can't be collected anonymously.
7. If that verified number already has a pending request, the guest sees "Your request
   is waiting for the hosts" instead of the lookup.

### Requests (organizer)

- New `guest_requests` table: `wedding_id`, `kind` (`number_change` | `join`),
  `phone` (verified), `name`, `note`, `household_id` (number change only),
  `status` (`pending` | `approved` | `declined`), `decided_by_user_id`, `decided_at`.
- New **Requests** page in the wedding, with a pending count on the wedding page and
  dashboard.
- Approving a **number change**: the organizer picks the member to put the number on,
  or adds a new member to that family with the requester's name. The number then
  becomes a login number.
- Approving a **join**: the organizer either adds the requester as a member of an
  existing family (search by family name), or creates a new family with the requester
  as its main contact. Their number becomes a login number either way.
- Declining needs no reason. The requester sees "The hosts could not approve this,
  please contact them" on their next login.
- Approvals and declines go in `rsvp_changes` when they touch a household.

### Per-family links are removed

The app is not in production, so no per-family link has been sent to anyone. Phone
login replaces them completely (owner's decision):

- Remove the `/i/:token` routes and everything only they need: `households.token` and
  `regenerate_token!`, `Household#guest_url`, the per-family "Send on WhatsApp", "Mark
  shared" and "New link" actions (`Weddings::SharesController`), `link_shared_at`, the
  "Not yet shared" filter, and the `link_shared_at` export column.
- The guest pages (reply, asks, push subscriptions, calendar file) move under
  `/w/:invite_token/...` and need a guest session.
- The guest list's share action becomes the wedding's public invite link.
- **A family with no phone at all** (an elder, say) is handled by the organizer, who
  already can edit any family's reply, members and travel. *(Builder: the organizer's
  family page should make that obvious, e.g. "No login numbers. You can reply for this
  family here.")*

### Sending codes

- `Otp::Sender` interface with `deliver(phone:, code:, channel:)`. Implementations:
  - `Otp::Msg91Sender`: WhatsApp through MSG91's WhatsApp template API, and SMS through
    MSG91's flow or OTP API with the DLT template id.
  - `Otp::LogSender`: development and test. It writes "Code for +91… is 123456" to the
    log, and keeps sent messages in memory in tests.
- Configuration via environment: `MSG91_AUTH_KEY`, `MSG91_SMS_TEMPLATE_ID` (DLT
  approved; the 6-letter sender header is attached to the template inside MSG91,
  not sent by the app), `MSG91_WHATSAPP_NUMBER`, `MSG91_WHATSAPP_TEMPLATE` (a
  Meta-approved authentication template, in English and Hindi). If they are missing in production, guest
  login shows "Login by phone is not available yet, please contact the hosts". It does
  not crash.
- SMS text (EN, and HI for Hindi households and pages): "Your VivahDesk code for
  {wedding} is {code}. It expires in 10 minutes. Do not share it." The DLT template
  must use the variable names `code` and `wedding`. The app passes variables only.
- WhatsApp codes must use Meta's authentication template category, whose wording
  is fixed by Meta ("{code} is your verification code", with an optional
  do-not-share line and expiry footer) and cannot name the wedding. The app sends
  the code as the body variable and as the copy-code button value. Checked against
  MSG91's docs on 2026-12-02.
- Sending happens in the request, with a short timeout. A provider failure shows "We
  couldn't send the code, try SMS instead" or "try again".

### Languages

All new screens in English and Hindi, following the page's language toggle as today.

### Privacy

- The public page shows no personal data.
- Numbers shown to anyone other than the family's logged-in members are always masked.
- The privacy note on the guest page is updated to mention login numbers and requests.
- Guest sessions and requests are deleted with their wedding. Declined requests are
  deleted after 30 days *(my call)*.

## Decisions from the builder check

- **Serving the family pages:** a "current household" concern resolves the household
  from the guest session only. The guest page, asks, push subscriptions and calendar
  all use it, under `/w/:invite_token/...`.
- **Push subscriptions** made in a guest session record that session. When the session
  ends (log out, number removed, expiry), its push subscriptions are deleted.
- **Duplicate numbers:** uniqueness is checked only when a number is added or changed,
  so old duplicates never block unrelated edits. CSV import still imports the member
  but leaves the duplicate number off, and lists those rows in the import preview as a
  warning. The family picker after login stays as a permanent safety net.
- **Legacy `households.phone`:** a data migration copies it onto the main contact when
  the main contact has no phone. From then on only member phones are login numbers; the
  household column stays for display and import only.
- **Removing your own number:** a guest can't remove the number they are logged in
  with. The button is not shown for it, and the server refuses it.
- **Verified but not on a family:** a short-lived signed cookie (30 minutes) holds the
  verified number. Lookups and requests need it; it is not a guest session.
- **Declined requests:** the guest sees "The hosts could not approve this" each time
  they verify that number, until they send a new request. They can send a new one at
  any time, with at most one pending request per number per wedding.
- **Roles:** only owner and organizer exist; both can decide requests.

## What the builder decides

The exact page layouts within the Noir Aurora styles, the throttle numbers within the
limits above, the name-matching details within the stated rules, and the MSG91 API
calls (from MSG91's current docs).

## Before launch (owner)

- An MSG91 account, plus a WhatsApp sender number and a Meta-approved
  authentication template with a copy-code button. Meta only lets verified,
  higher-tier business numbers send authentication templates (MSG91 cites about
  2,000 business-initiated conversations a day per number), so a new number may
  have to start with SMS only: leave the WhatsApp variables unset until then.
- DLT registration (business entity, 6-letter sender header, SMS template). The SMS
  fallback only works after this.
