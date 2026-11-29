# Wedding Manager Roadmap

Date: 2026-11-29. Status: agreed in conversation; only pieces 1 and 2 are designed and planned.

## Product in one line
A one-stop workspace for running an Indian wedding. Organizers (bride, groom, families, planner) plan it together and guests take part through a simple link, on the web and in iOS/Android apps.

## Scope rules
- Everything that helps *run* the wedding is in scope, including ideas seen in competing apps (Weddingkart, Baraati, The Knot, WedMeGood, WeddingWire, GuestyList, MyWed).
- **Out of scope:** vendor discovery, ratings and lead generation (marketplace), and gift registries. Organizers can still add vendors they have already hired, privately.
- Build from ideas. Write our own templates, copy and designs; do not reuse competitors' text, images or layouts.
- Payments are skipped for now. The vendor ledger records money but does not move it.
- Competitor details come from app-store listings and marketing pages and are unverified. Try Weddingkart and Baraati hands-on before designing pieces 8 to 11.

## Pieces, in build order

| # | Piece | Includes | Status |
|---|---|---|---|
| 1 | Foundation | Rails app, login, weddings, roles, invites, events | Designed and planned |
| 2 | Guests and RSVP | Households, personal links, RSVP, meal preference, plus-ones, WhatsApp share links, CSV import/export, Hindi | Designed and planned |
| 3 | Vendors, budget and menus | Vendor book, bill uploads, advance and balance ledger (private to organizers), planned vs actual budget, per-event food menus | To design |
| 4 | Invitation builder | Templates, canvas editor, image and PDF output, share on WhatsApp | To design |
| 5 | Announcements and reminders | Broadcast to all, one event or one side; automatic RSVP reminders; schedule feed; push | To design |
| 6 | Mobile apps and check-in | Hotwire Native iOS/Android, per-event QR check-in, push | To design |
| 7 | Photo gallery | Albums, resumable uploads, guest uploads, storage limits | To design |
| 8 | Wedding website | Public site with templates, optional custom domain, private or public RSVP | To design |
| 9 | Travel and stay | Arrival details, hotel and room allocation, pickups per guest | To design |
| 10 | Seating | Tables and seating chart per event | To design |
| 11 | Checklist and timeline | Task checklist with owners, countdown, ritual timeline | To design |
| 12 | WhatsApp Business API | Automated sending, one-tap RSVP buttons, message templates; SMS | To design, needs budget |
| 13 | Planning assistant | Answers and next-step suggestions | Last |

## Add-ons to earlier pieces
- Guest address collection for physical invitations: add to piece 2 after it ships.
- Offline check-in: add to piece 6 after the first version.
- Several weddings per planner account: after piece 7, if planners turn out to be a real customer group.

## Notes
- The order above keeps the original sequence. Vendor ledger and co-organizer sharing are what we believe sets us apart, so piece 3 should not slip.
- Before real weddings: always-on hosting, database backups, native-speaker review of Hindi, and a legal review of data handling.
