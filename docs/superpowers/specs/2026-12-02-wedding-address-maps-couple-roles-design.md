# Wedding address, Google Maps search, and bride and groom roles

Status: approved by the owner, 2026-12-02.

## Why

An Indian wedding usually happens at one place, such as a resort, a farmhouse or a
hotel. Its events move between halls, lawns and terraces of that place. Today every
event asks for its own address and a pasted map link. That means retyping the same
address, and a pasted link that is easy to get wrong. The owner wants:

- the address asked once, on the wedding;
- a Google Maps search, so the place is picked rather than pasted;
- the couple to be able to work on their own wedding.

## Goals

- The wedding has an address. A new event starts with it filled in; the organizer
  types the event's venue name (hall, lawn) and may change the address.
- Address fields on the wedding and the event are a Google Maps place search. The
  guest's "Open in maps" button opens the exact place.
- When the wedding address changes, the organizer is asked whether events still on
  the old address should move to the new one. If yes, those events get the new
  address, their venue names are cleared, and families who said they are coming are
  told.
- Two new roles, Bride and Groom, with the same access as an organizer.

## Non-goals

- No live link between an event and the wedding address. An event keeps its own
  copy; it changes only through the confirmation step below or by editing the event.
- No map embed or pin on the guest page. A button that opens Google Maps is enough.
- No message to families who have not replied or said no.
- No new wedding-level history log. The change is recorded in each notified
  family's existing history.

## Anti-goals (failure even if it works)

- A guest who said yes reaches the old place because nobody told them.
- An event at a different place (a hotel across town) is moved by mistake.
- The organizer is left not knowing which events now need a venue name.
- The app breaks, or the form becomes unusable, when no Google key is set.

## Approaches considered

1. **Google Places search on the address field (chosen).** Exact place and a
   reliable maps link. Needs a Google Cloud browser key with billing; usage stays
   inside Google's free monthly allowance at this scale.
2. Plain text address, with the maps link built from the text. No Google account,
   but the pin is less exact and there is no search, which the owner asked for.
3. Events linked live to the wedding address. Breaks as soon as one event is at a
   different place.

## Design

### Data

- `weddings`: new `address` (text) and `place_id` (string), both optional.
- `events`: new `place_id` (string). `map_url` is removed. The app is not in
  production, so no pasted links need keeping. *(My call; this replaces "pasted
  links stay until the address changes" from the conversation.)*
- `memberships.role` and `member_invites.role` accept `bride` and `groom`.

### Wedding form

- A new **Address** field after the dates, with a hint: "Where the wedding takes
  place. New events start with this address."
- With a Google key, it is a place search. Picking a result fills the address text
  and stores the `place_id`. Typing over the address afterwards clears the stored
  `place_id`, so the two never disagree.
- Without a key, it is a plain text area.

### Event form

- A new event starts with the wedding's `address` and `place_id`. Venue name starts
  empty.
- The address field behaves as on the wedding form. The "Map link" field is gone.
- The events list shows a **Venue needed** badge on any event without a venue name.
  *(My call: derived from a blank venue name, no extra column.)*

### Guest "Open in maps" button

- Shown when an event has an address.
- The link is a Google Maps URL:
  `https://www.google.com/maps/search/?api=1&query=<address>&query_place_id=<place_id>`,
  with `query_place_id` left out when there is no place. This needs no key.

### Changing the wedding address

1. On saving the wedding form, if the address text changed (compared after
   squishing whitespace) and the old address was not blank, the app finds the
   **matching events**: events of this wedding, hidden ones included, that start in
   the future and whose address, squished, equals the old wedding address. A
   first address on a wedding never matches events, so events without an address
   are never touched. *(My call.)*
2. If there are none, the wedding saves as usual.
3. If there are, nothing is saved yet. A confirmation page shows the new address,
   lists the matching events by name, date and current venue, and asks: "These
   events use the old address. Update them too?" It has two buttons:
   - **Update the events too**: saves the wedding, and in the same transaction sets
     the new `address` and `place_id` on each matching event and clears its
     `venue_name`. The organizer lands on the events list with: "Updated the
     address on Mehendi, Sangeet and Wedding. Their venue names are now empty;
     please add them." Those events show **Venue needed**.
   - **Only the wedding**: saves the wedding only. Nobody is notified.
   The page carries the submitted form values, and a Back link returns to the form.
   A cover image chosen on the form is uploaded when the confirmation page is
   shown and carried as its signed blob id, so it is not lost. *(My call.)*
   If any other field on the form is invalid, the form re-renders with its errors
   first; the confirmation page only appears for a form that would save.
4. After **Update the events too**, a background job notifies the families:
   - Who: kept households of the wedding whose `response` is `attending`. Only
     when at least one updated event is visible to guests. A reply is per family,
     not per event, so every coming family is told. *(My call.)*
   - What: one message per family, however many events changed. "The venue
     address for {wedding} has changed to {address}. See the details: {invite
     link}". English or Hindi, following the household's language.
   - How: a phone notification to each of the family's push subscriptions, and a
     WhatsApp template message to the main contact's phone (the member flagged as
     main contact, else the household phone, as event reminders do) when the family allows
     WhatsApp messages (`whatsapp_reminders`). The WhatsApp template name comes from
     `WHATSAPP_VENUE_CHANGE_TEMPLATE` (default `venue_changed`), with parameters
     wedding title, new address and invite link.
   - Each notified family gets an `rsvp_changes` row of a new kind
     `venue_changed`, with the organizer as the actor and the new address as the
     value.
   - A failure for one family is logged without the phone number and does not stop
     the others.
5. The rest of the team does not get a message. The flash names the change, and the
   family history records who made it.

### WhatsApp sending

The app sends WhatsApp through `Whatsapp::Provider`, chosen by
`WHATSAPP_PROVIDER`. Only `Whatsapp::LogOnly` exists today, so until a real driver is
added the WhatsApp part of this notice and of event reminders is only logged. A
real MSG91 driver is a separate piece of work.

### Bride and groom roles

- `Membership::ROLES` becomes `owner organizer bride groom`. Bride and groom pass
  every check an organizer passes. Owner-only actions (delete the wedding, export
  its data, manage members and invites) stay owner-only.
- The members page replaces the owner/organizer toggle with a role select and Save
  per member, still owner-only. The rule that a wedding keeps at least one owner is
  unchanged.
- The invite form's role select lists all four roles.
- Labels: Bride / दुल्हन, Groom / दूल्हा. More than one person may hold a role.
- An owner may change their own role, as long as another owner remains.

### Export

The wedding export gains the wedding's `address` and `place_id`, and the events
file swaps `map_url` for `place_id`. *(My call; exports stay complete.)*

### Google key

- `GOOGLE_MAPS_BROWSER_KEY`: a browser key restricted by HTTP referrer to the app's
  host, with the Places API (New) and Maps JavaScript API enabled.
- The Maps script loads only on the wedding and event forms, and only when the key
  is set.

### Languages

All new text is in English and Hindi.

## What the builder decides

- The Places widget and its Stimulus wiring (`PlaceAutocompleteElement` or the
  legacy Autocomplete).
- The confirmation page layout within the Noir Aurora styles.
- The job's name and its queue.
- The exact message wording within the meaning above.

## Before launch (owner)

- A Google Cloud project with billing, the Places API (New) and the Maps JavaScript
  API enabled, and a referrer-restricted browser key.
- A Meta-approved WhatsApp utility template for the venue change, in English and
  Hindi, once a WhatsApp driver exists.
