# Open leads for people who did not get a seat (Company org, 2026-11-26)

## The problem
The Leads tab was empty. All 5 leads in the org were **converted**: the wizard's Apex (`RegistrationHandler`) created a lead and converted it into a Contact + Account
in the same step, for every new email and every outcome. A converted lead ("Closed - Converted") is hidden from all normal lead lists. No flow touches Lead.
Pending and rejected people therefore existed only as Contacts.

## The rule now (Option 1)
| Outcome | Contact + Registration | Open Lead |
|---|---|---|
| **Booked** (seat free) | yes (unchanged) | none; any earlier open lead for that email is **closed** |
| **Pending** (full, special requests on) | yes (unchanged: the registration and Emails C/D need a Contact) | **yes** |
| **Turned away** (full, no special requests) | Contact + Closed Lost Opportunity as before, no registration | **yes** |
| **Rejected** (approver declines) | unchanged | keeps the lead it got when it was pending |
| **Approved** | unchanged | the lead is **closed** by the VIP Outcome flow |

An "open lead" = Status **Open - Not Contacted**, Lead Source **Web**, Description saying why (for example `Special request pending approval: Design Jam Live (REG-0652)`).
There is never more than one open lead per email. A closed lead gets the status **Closed - Not Converted**.
It is a second record for the same person (a Lead plus the Contact); that is the price of keeping the registration emails working.

## What changed
| What | Where | Change |
|---|---|---|
| Apex `RegistrationHandler` | Company org | Two new methods: `ensureOpenLead` (called for turned-away and pending) and `closeOpenLeads` (called when booked). Nothing else changed. |
| Flow `VIP_Outcome` (now version 4) | Company org | New step **Close Open Leads** on the Approved path, right after "Take Seat": sets the person's open lead to Closed - Not Converted. |
| Apex test class `RegistrationHandlerLeadTest` | Company org | 7 new tests (below). Your existing `RegistrationHandlerTest` and `EventControllerTest` are untouched and still pass. |
| Back-fill | one-off script | 16 open leads created for people who were already Pending or Rejected. |

**Tests (all pass, 17 of 17 with your existing ones):** booked person gets no open lead; pending leaves a lead and keeps the contact; full event leaves a lead and no registration;
a second request does not create a second lead; getting a seat closes the earlier lead; **approval closes the lead** (runs the flow); **rejection keeps the lead** (runs the flow).

## Files (all outside `force-app`, because they belong to the Company org only)
- `force-app/main/default/classes/RegistrationHandler.cls` (new), `RegistrationHandlerLeadTest.cls`
- `force-app/main/default/flows/VIP_Outcome.flow-meta.xml` (new version)
- `company-org/backup/RegistrationHandler.before-lead-change.cls` and `VIP_Outcome.before-lead-change.flow-meta.xml` (the originals)
- `scripts/apex/backfillLeads.apex` (safe to run twice; it skips anyone with an open lead)
- `scripts/apex/removeDemoData.apex` now also deletes the demo leads (`@demo.example.com`)

## How to undo
Redeploy the two backup files, then deploy the original flow: `sf project deploy start -m ApexClass:RegistrationHandler` from a project that contains the backup `.cls`, and the backup flow the same way.
Leads that were created stay; delete them in the Leads tab or with a short Apex script.

## Where to see it
App Launcher -> **Event Registration** -> **Leads** -> choose the list view **All Open Leads** (the default "Recently Viewed" is empty for a new user).
The **Event Organizer** profile has Lead access (create, read, edit, delete); the Approver and Normal User do not see Leads.

## Things to know
- A person who is **both** a Contact and an open lead is expected. Close the lead when you have followed up, or let approval close it.
- The back-fill used each person's latest Pending/Rejected registration for the description.
- Existing converted leads (the original 5) stay converted.

---

## Update 2026-11-27: the interest list for full events that take no special requests

**The rule.** When an event is **full** and **Allow Special Requests is off**, nobody can register. The wizard now lets the visitor join that event's **interest list** instead.
No new object was created. (An Event Interest object was tried and removed again the same day.)

What happens when someone joins the list:
1. **Contacts are checked first.** If the email already belongs to a Contact, no Lead is created. The interest is kept on a **Closed Lost opportunity** linked to that Contact.
2. **Not a Contact:** their open Lead is reused, or a new Lead is created with everything they typed: first and last name, email, phone, job title, company (for someone who chose "Individual", or left it blank: "<First> <Last> (Individual)", a personal Account of their own), qualification and years of experience. Status "Open - Not Contacted", source Web.
3. The Lead is **not converted**, so the person is **not** a Contact. It stays a Lead until someone follows up.
4. The **interest list is kept in the Lead's Description**, one line per event: `Interested in: <event name>`. Joining the same event twice adds nothing. Joining another full event adds another line to the **same** Lead.
5. A Closed Lost opportunity is still created (once per person per event), so the lost demand stays in the numbers.

**In the wizard (step 3):** events are split into **Open for booking** (seats, or full with special requests) and **Interest list** (full, no special requests). Picking one of the interest-list events changes the button to **Join interest list**, and the confirmation screen says so.

**Unchanged:** events that take special requests still go to **Pending Approval**; seats still book as before.
**Changed:** a full, no-special-requests submit used to turn the person into a Contact and also leave an open lead. Now they stay only a Lead (unless they were already a Contact).

**Files** (Company org only): `force-app/main/default/classes/RegistrationHandler.cls`, `force-app/main/default/classes/RegistrationHandlerInterestTest.cls`, `force-app/main/default/lwc/registrationWizard/`.
Originals before this change: `company-org/backup/before-interest/`.
**Tests:** 25 pass (EventControllerTest 2, RegistrationHandlerTest 10, RegistrationHandlerLeadTest 7, RegistrationHandlerInterestTest 6).

**One step for you:** the wizard is part of the public Experience site. After a wizard change, open **Setup > Digital Experiences > Event Registration > Builder** and click **Publish**, otherwise visitors may keep seeing the old form.

---

## Update 2026-11-27: wizard redesign (light and dark mode)

New look for the public wizard: event cards with a date badge, a seat bar (green, amber for 5 or fewer seats, red when full) and a status chip; coloured result screens (booked, request sent, interest list) with a short summary; a sun/moon switch in the top right that remembers the visitor's choice (falls back to the device setting). Forms use plain HTML inputs so both themes look right; validation is done in the component (required fields, email format, 0-60 years).

**Changed:** `force-app/main/default/lwc/registrationWizard/` (html, css, js); `EventController` now also returns `maxSeats` (for the seat bar) and its test checks it. Originals: `company-org/backup/before-redesign/`.
**Tests:** 25 pass. **Publish** the Experience site afterwards, otherwise visitors keep the old look.

---

## Update 2026-11-30: Venues, seats and multi-seat booking

**Data model** (all in `force-app/main/default/`): `Venue__c` -> `Venue_Section__c` (rows x seats per row; saving it generates the seats) -> `Seat__c` (named like Gold-B-7).
`Registration_Seat__c` holds one row per seat on a booking; its unique key (event + seat) makes a double booking impossible. `Event__c.Venue__c` is a lookup; the event's Max Seats now come from the venue (Event Init Seats flow). Events with no venue keep a typed Max Seats and book one seat, as before.
**Rules:** a booking holds 1 to 5 seats and must name them when the event has a venue; the seats must be free for that event; the seat count (not 1) comes off the event (`sit_engine`, `VIP_Outcome`). A full event that takes special requests stores only how many seats were asked for; no seats are given until/unless an organizer assigns them.
**Wizard:** new step 4 "Choose seats": a seat map for open events, a 1-5 picker for full events with special requests. Full events without special requests still join the interest list from step 3.
**Apex:** `RegistrationHandler` (seat checks, saves seats), `EventController.getSeatMap`, `VenueSectionHandler` + trigger. **Tests:** 37 pass. **Permissions:** Organizer full access to the four objects (profile), Approver read, admin via permission set `Venue Seating Admin`.
Originals: `company-org/backup/before-venue/`. Publish the Experience site for the wizard change.

## Update 2026-11-30 (b): event photo cards
`Event__c` gained **Tagline** (120 characters), **Description** (long text) and **Image URL** (an https link to a photo). The event cards in the wizard now show the photo (or a coloured block with the event's initial when there is no URL), the date badge on it, the name, tagline, time, seat bar and chip, and a **Details** link that opens a popup with the full description. Fields are on the Event page layout and readable by the public guest profile.
If a photo does not show on the public site, add its host under Setup > CSP Trusted Sites (image source).

## Update 2026-11-30 (c): new visitor flow
Everyone lands on the **event page** (photo cards + Trending). Clicking an event starts the booking with that event already chosen: first-time visitors go Your details -> Your work -> seats (or how-many / confirm); visitors whose details are saved on the device go straight to the seat page. A strip (and a side card) shows the chosen event with **Change event**. "Register for another event" returns to the event page. Wizard only; no Apex or data change.

## Update 2026-11-30 (d): new theme and home page
The wizard was restyled: light grey page, black accent, pastel cards, round shapes, handwritten "events" wordmark. Home page = "What is events" band, date circles (ALL + one per event date), status chips with counts (All, Seats available, Almost full, Needs approval, Interest list), search, and round-photo event cards. Seat page: sections as grey cards with round seats; black summary card. Result: ticket with reference and an "Add to calendar" (.ics download). Wizard only; no data change. Originals: `company-org/backup/before-theme/`.

## Update 2026-11-30 (e): no section names, no calendar button
Visitors now see one seat map: rows A, B, C... and seats named like B-3. Sections are still how an organizer builds a venue (blocks of rows x seats), but their names (Gold, Silver) are not shown; rows continue lettering across a venue's sections (max 26 rows per venue) and seats are named Row-Number. Existing seats were renamed in place and the Seat Labels on existing bookings were rebuilt. The "Add to calendar" button was removed from the ticket. Apex: `VenueSectionHandler` (naming + 26-row check), tests updated (16 pass).
