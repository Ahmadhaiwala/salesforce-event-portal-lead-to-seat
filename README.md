# Salesforce Event Portal: from lead to seat

A public event-booking portal built on Salesforce. A visitor finds an event, picks their **exact seats**, and gets a ticket. If the event is full, the system either routes a special request to an approver or keeps the person as a **lead** so the organizer can reach out later. The whole pipeline, from first interest to a named seat, runs on Salesforce with no manual work.

![The event page, shown in a browser window](docs/images/desktop-home.png)

![The same site on a phone: event list, seat picker, interest list sheet and ticket](docs/images/phones-showcase.png)

## Try it live

**Open the live site: https://orgfarm-c2b5685374-dev-ed.develop.my.site.com/**

It works on a phone or a computer, and you don't need to log in. On a phone, scan this code with the camera:

<p align="center"><img src="docs/images/qr-live-demo.png" alt="QR code for the live demo" width="200"></p>

Things to try:
- Filter the events by date and by status, then open an **open** event and pick exact seats (up to 5).
- Open a **full** event with no special requests to see the interest-list popup.
- Use the browser's phone view, or your own phone, to see the phone layout.

This is a demo on a free Salesforce Developer org, so please keep in mind:
- The events and people are demo data. Use a made-up name and email, such as `you@example.com`, when you book.
- Bookings you make stay in the demo until the data is reset.
- Free orgs have a daily email limit, so confirmation emails may not be sent.
- A free org can be paused or expire, so the site may not always be available.

## The goal

Running an event with a fixed number of seats by hand causes the same problems every time:

| Problem | How this project handles it |
|---|---|
| Duplicate registrations | Apex checks for an existing booking by the same person for the same event |
| Two people promised the same seat | Exact seat selection, a row lock while a booking is checked, and a unique key per event and seat |
| Special requests after the event is full | Pending approval, routed to the event owner or an approver |
| People who missed out are forgotten | They are kept as Leads (and an interest list), so they can be invited next time |
| Emails sent by hand | Flows send the confirmation, the approval result and a reminder the day before |
| No view of demand | Reports and a dashboard on registrations, seats and follow-ups |

## What it does

1. **Public site, no login.** An Experience Cloud (LWR) site shows upcoming events as cards, with a date strip, status filters and search.
2. **Pick exact seats.** Opening an event shows a seat map. A ticket holds 1 to 5 seats. Taken seats are greyed out.
3. **Three outcomes**, depending on the event:
   - Seats free: the booking is **Confirmed** and the seat count drops by the seats booked.
   - Full, but special requests are allowed: the request becomes **Pending Approval** with a seat count, and goes through an approval process.
   - Full, no special requests: the visitor joins an **interest list** in a popup. They are kept as a Lead.
4. **Venues.** An organizer builds a venue from blocks of rows and seats. Saving a block creates every seat. An event's capacity comes from its venue.
5. **Back office.** Three profiles (attendee, approver, organizer), four reports and a dashboard.

## See it in action

These are screenshots of the live site, taken in a desktop browser and in a phone-sized window.

### Pick an event, filter by date and status

The home page has a date strip (one circle per event date), status chips with live counts, search, and an event card for every event. A coloured dot and text on each card say whether it has seats, is almost full, needs approval, or is full.

![Filtering the events](docs/images/desktop-filters.png)

### Choose exact seats

An open event opens a seat map. Grey dashed seats are taken, black seats are yours, and a ticket holds up to 5. The black card on the right keeps the summary and the Book button in view.

![Choosing seats](docs/images/desktop-seats.png)

### A full event with no special requests: join the interest list

A popup (a bottom sheet on a phone) takes the person's details. They are saved as a Lead so the organizer can reach out if a seat opens up.

![Interest list popup](docs/images/desktop-interest-popup.png)

### The ticket

After booking, the guest sees a ticket with the reference and the seats they hold.

![Ticket](docs/images/desktop-ticket.png)

### On a phone

The phone layout drops the intro band, keeps search, dates and chips in swipeable rows, and turns each event into a tall tap target. The seat page pins its summary and Book button to the bottom of the screen.

![Phone flow from event list to ticket](docs/images/phones-full-flow.png)

## How it is built

### Data model

| Object | Purpose |
|---|---|
| `Event__c` | An event: start time, status, special-requests flag, tagline, description, image URL, venue lookup, max and remaining seats |
| `Registration__c` | One booking. Master-Detail to Event. Holds status, seat count (1 to 5) and seat labels |
| `Venue__c` | A place. Its total seats are a roll-up of its sections |
| `Venue_Section__c` | A block of rows × seats per row. Saving it generates the seats |
| `Seat__c` | One physical seat, named like `B-7` (row letters continue across a venue's sections, up to 26 rows) |
| `Registration_Seat__c` | One row per seat on a booking. A unique key (`eventId-seatId`) makes a double booking impossible |
| Standard objects | `Lead`, `Contact`, `Account`, `Opportunity` (a deal per booking), `OpportunityContactRole` |

### Automation (Flows)

| Flow | Trigger | What it does |
|---|---|---|
| `Event_Init_Seats` | Before save, event created | Sets Max and Remaining seats from the venue's total |
| `sit_engine` | After save, registration created as Confirmed | Takes the booked seats off the event, marks the deal Closed Won, sends the confirmation email |
| `VIP_Prep` | Before save, Pending Approval | Copies the event owner onto the request so the approval can route to them |
| `VIP_Auto_Submit` | After save, created as Pending Approval | Submits the request to the **VIP Request** approval process |
| `VIP_Outcome` | After save, status changed to Approved or Rejected | Approved: takes the seats off (never below zero), wins the deal, closes the open lead, emails the guest. Rejected: loses the deal, emails the guest |
| `Event_Reminder_24h` | Scheduled, daily at 8 AM | Emails everyone booked on an event that starts tomorrow |

Validation rules: `Block_When_Full` (on Registration), `Seat_Count_One_To_Five`, `Venue_Or_Max_Seats`, `Rows_And_Seats_In_Range`.

### Apex

| Class | Role |
|---|---|
| `RegistrationHandler` | `registerCandidate()`: validates input, locks the event row (`FOR UPDATE`), decides the outcome, finds or creates the Contact (through a Lead conversion, reusing an Account with the same company), checks seats, creates the Opportunity and Registration, saves the held seats, and keeps or closes Leads |
| `EventController` | `getOpenEvents()` (cacheable) feeds the event cards; `getSeatMap()` returns the live seat map |
| `VenueSectionHandler` + `VenueSectionTrigger` | Generates seats from a section and enforces the 26-row limit |
| Tests | One test class per area, including double-booking, 5-seat limit, interest list and lead handling |

The classes are `without sharing` and pinned to **API version 62**, because on newer versions Salesforce blocked guest users from reading records even from `without sharing` code.

### Front end (LWC)

`registrationWizard` is one Lightning Web Component that runs the whole public site:

- Event page: intro, date strip, status chips with counts, search, event cards
- Booking flow: details, work, seat map (or "how many seats" for a full event), result ticket
- Interest-list popup (a bottom sheet on phones)
- Remembers the visitor on their device (local storage for details, session storage for place in the visit), so a returning visitor goes straight to the seat map
- Phone layout, DM Sans font (stored as a static resource, since the site blocks outside fonts)

### Security

- Visitors are **guest users**. The guest profile has almost no access; the Apex does the safe work for them.
- Profiles: `Normal User` (attendee), `Event Approver` (read-only, can approve any event), `Event Organizer` (manages events, venues, seats, registrations, leads, accounts). A permission set `Venue Seating Admin` covers admins.
- Approvals are submitted in the event owner's name, because guests cannot submit approvals.

## How I built it, step by step

1. **Data model and rules.** Event and Registration objects, the roll-up of confirmed seats, and the validation rule on Registration.
2. **Seat automation.** Flows to initialise seats and take seats off on booking, plus the confirmation email.
3. **Approvals.** The VIP Request approval process and the four small flows around it (prep, submit, outcome, emails).
4. **Leads.** Apex that keeps people who did not get a seat as open Leads, closes them when they get one, and an interest list for full events with no special requests.
5. **Public site.** Experience Cloud site, guest permissions, and the wizard LWC.
6. **Reports, dashboard and profiles.** Four reports, one dashboard, and the three profiles with their tab and app limits.
7. **Venues and seats.** Venue, section and seat objects, the seat generator, exact seat selection, the 5-seat limit and the double-booking protection.
8. **UI redesign.** A new theme, event cards, date and status filters, popups instead of screens, phone layout.
9. **Demo data.** Scripts that load five venues, 80 people and 16 events with every case: open, almost full, full with requests, full with an interest list.

## Repository layout

```
force-app/main/default/   The whole Salesforce project, one deployable folder
  objects/                Event, Registration, Venue, Venue Section, Seat, Registration Seat (fields, validation rules)
  classes/                Apex: RegistrationHandler, EventController, VenueSectionHandler and their tests
  triggers/               VenueSectionTrigger
  flows/                  Event_Init_Seats, sit_engine, VIP_Outcome
  lwc/registrationWizard/ The public site component
  staticresources/        DM Sans font
  approvalProcesses/      VIP Request approval process
  profiles/ permissionsets/ roles/ layouts/ tabs/ applications/ flexipages/ listViews/
  reports/ dashboards/    Four reports and the dashboard
scripts/apex/             Demo data loaders and cleanup scripts (venue-demo/ runs in order 1 to 3)
docs/                     Project documentation, build guide, demo guide, speech, and the slide deck
_review/                  Files kept out of the deploy on purpose (see docs/MERGE_NOTES.md)
```

## Deploy it yourself

Requires the Salesforce CLI (`sf`) and a Developer Edition org with Experience Cloud.

```bash
# 1. log in
sf org login web --alias event-org

# 2. check first without changing the org (optional), then deploy everything
sf project deploy validate -d force-app -o event-org
sf project deploy start -d force-app -o event-org

# 3. create a Digital Experiences (LWR) site, add the registrationWizard component to its home page, then publish
sf community publish -n "Event Registration" -o event-org

# 4. load demo data, in order (venue-demo/0-wipe-everything.apex deletes data, so only run it when you want a reset)
sf apex run -f scripts/apex/venue-demo/1-venues-and-people.apex -o event-org
sf apex run -f scripts/apex/venue-demo/2-events-and-bookings.apex -o event-org
sf apex run -f scripts/apex/venue-demo/3-interest-list.apex -o event-org
```

Note: this folder was merged from earlier layered folders (see `docs/MERGE_NOTES.md`). Documents in `docs/` were written during the build and call the working org the "Company org".

Replace placeholders before deploying: the org-wide sender address in the flows (`event-team@example.com`), your org alias, and the demo approver user in the approval process.

## Things I learned

- **Where a validation rule lives matters.** Put on Event, it blocked the flow's own seat update. On Registration it works.
- **Guests need explicit permission** on every new field, even in `without sharing` Apex.
- **The Status default is "Confirmed".** Inserting a registration without a status still starts the seat flow. For bulk loads, insert as Approved and update afterwards.
- **A free Developer org has a daily email limit.** A large data load can use it up.
- **The Experience Builder keeps its own copy of components.** Publish from a fresh tab, or publish from the CLI.
- **Seat counts belong to flows, the lock belongs to Apex.** The lock stays until the transaction ends, so the Apex check, the flow update and the unique key all agree.

## Documentation

See [`docs/`](docs): the full project documentation, a manual build guide (every click), a demo guide, profile details, the speech and a study guide. The slide deck is in [`docs/presentation`](docs/presentation).
