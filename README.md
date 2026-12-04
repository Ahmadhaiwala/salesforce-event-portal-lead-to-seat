# Salesforce Event Portal: from lead to seat

**Version 2.** A public event-booking portal built on Salesforce. A visitor finds an event, chooses how many seats they need, and gets a ticket. If the event is full, the system either routes a special request to an approver or keeps the person as a **lead** so the organizer can reach out later. The whole pipeline, from first interest to a confirmed seat count, runs on Salesforce with no manual work.

Version 2 moves the project onto **standard objects**: an event is a `Product2` and a booking is an `Opportunity`. The old custom objects (`Event__c`, `Registration__c`) and the seat map are gone. Version 1 (custom objects) is still in the git history at commit `40ed2ce`.

![The event page, shown in a browser window](docs/images/desktop-home.png)

![The same site on a phone: event list, seat picker, interest list sheet and ticket](docs/images/phones-showcase.png)

## Try it live

**Open the live site: https://orgfarm-c2b5685374-dev-ed.develop.my.site.com/**

It works on a phone or a computer, and you don't need to log in. On a phone, scan this code with the camera:

<p align="center"><img src="docs/images/qr-live-demo.png" alt="QR code for the live demo" width="200"></p>

Things to try:
- Open the **calendar** button next to the dates and pick an exact day, or filter by status.
- Open an **open** event and choose how many seats you want (1 to 5, shown as chairs).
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
| Two people promised the last seats | A row lock on the event while a booking is checked, and a check that the seats asked for are still left |
| Special requests after the event is full | Pending approval, routed to the event owner or an approver |
| People who missed out are forgotten | They are kept as Leads (and an interest list), so they can be invited next time |
| Emails sent by hand | Flows send the confirmation, the approval result and a reminder the day before |
| No view of demand | Reports and a dashboard on bookings, seats and follow-ups |

## What it does

1. **Public site, no login.** An Experience Cloud (LWR) site shows upcoming events as ticket-stub cards, each with a status chip (open, almost full, needs approval, full) and a labelled button. A "This week" timeline banner lists what is coming, a calendar picker jumps to a date, and there are status filters and search. A profile pill in the header holds the visitor's name and the menu for editing their details or starting over.
2. **Choose how many seats.** Opening an event shows an event banner and one chair card per seat count (1 to 5, never more than are left). There is no seat map: an event just has a maximum and a remaining number of seats.
3. **Three outcomes**, depending on the event:
   - Seats free: the booking is **Confirmed** and the seat count drops by the seats booked.
   - Full, but special requests are allowed: the request becomes **Pending Approval** with a seat count, and goes through the approval process.
   - Full, no special requests: the visitor joins an **interest list** in a popup. They are kept as a Lead.
4. **Venues.** A venue has seats (the `Total_Seats__c` roll-up of its sections). An event at a venue starts with that many seats; an event with no venue gets a typed Max Seats.
5. **Back office.** Three profiles (attendee, approver, organizer), four reports and a dashboard.

## See it in action

These are screenshots of the live site, taken in a desktop browser and in a phone-sized window. The ticket screen was captured with a stand-in booking reply, so the reference shown on it (`REG-0042`) is an example.

### Pick an event, filter by date and status

The home page opens with a "This week" timeline of the next events. Below it are a date strip (one circle per event date), status chips with live counts, search, and a ticket-stub card for every event. Each card has a date block, a status chip (seats left, full, or needs approval) and a button that says what happens next.

![Filtering the events](docs/images/desktop-filters.png)

### Jump to an exact date

The calendar button next to the dates opens a month view. Days with events are marked, and tapping one shows only that day.

![Calendar picker](docs/images/desktop-calendar.png)

### Your details

The chosen event stays beside the form as a small ticket-stub card, with its time, seats left and a "Change event" link.

![Your details step](docs/images/desktop-details.png)

### Choose how many seats

An event banner sits on top, and below it are five chair cards. There is no seat map: the choice is only a number, and numbers above the seats left are disabled.

![Choosing seats](docs/images/desktop-seats.png)

### A full event with no special requests: join the interest list

A popup (a bottom sheet on a phone) takes the person's details. They are saved as a Lead so the organizer can reach out if a seat opens up.

![Interest list popup](docs/images/desktop-interest-popup.png)

### The ticket

After booking, the guest sees a ticket with the reference and the seats they hold.

![Ticket](docs/images/desktop-ticket.png)

### On a phone

The phone layout keeps search, dates and chips in swipeable rows, shows the form in one column, and fits the seat step on one screen without a scrollbar.

![Phone flow from event list to ticket](docs/images/phones-full-flow.png)

## How it is built

### Data model

| Object | Purpose |
|---|---|
| `Product2` (the event) | Standard object with custom fields: `Start_Date__c`, `Status__c`, `Allow_Special_Requests__c`, `Tagline__c`, `Venue__c`, `Event_Owner__c`, `Max_Seats__c`, `Remaining_Seats__c`. The standard `Description` and `DisplayUrl` hold the text and the image link |
| `Opportunity` (the booking) | Standard object with custom fields: `Event__c` (lookup to Product2), `Attendee__c` (lookup to Contact), `Registration_Status__c` (Confirmed, Pending Approval, Approved, Rejected, Interest List), `Seat_Count__c` (1 to 5), `Registration_Ref__c` (auto number `REG-0000`), `Event_Owner__c` |
| `Venue__c` | A place, with name, address, city and a total seat count |
| Standard objects | `Lead`, `Contact`, `Account` |

A confirmed or approved booking is a **Closed Won** opportunity, a pending one is open (Prospecting), and a rejected or interest-list one is Closed Lost.

> `Event__c` and `Registration__c` (with their approval process) are still in the folder, but nothing uses them. They remain in the org until they are deleted by hand.

### Automation (Flows and approval)

| Flow | Trigger | What it does |
|---|---|---|
| `Product2_Init_Seats` | Before save, event created | Sets Max Seats from the venue (or keeps the typed number) and starts Remaining Seats equal to it |
| `sit_engine_on_opportunity` | After save, booking created as Confirmed | Takes the booked seats off the event and sends the confirmation email |
| `Opportunity_VIP_Prep` | Before save, Pending Approval | Copies the event owner onto the booking so the approval can be submitted in their name |
| `Opportunity_VIP_Auto_Submit` | After save, created as Pending Approval | Submits the booking to the **Event Request Approval** process |
| `Opportunity_VIP_Outcome` | After save, status changed to Approved or Rejected | Approved: takes the seats off (never below zero), closes the open lead, emails the guest. Rejected: emails the guest |
| `Opportunity_Event_Reminder_24h` | Scheduled, daily | Emails everyone booked on an event that starts tomorrow |

The approval process `Event_Request_Approval` (on Opportunity) starts when `Registration_Status__c` is Pending Approval. Its final approval and rejection actions set the status and the opportunity stage.

Validation rules: `Block_When_Full` and `Seat_Count_One_To_Five` (on Opportunity), `Venue_Or_Max_Seats` (on Product2).

### Apex

| Class | Role |
|---|---|
| `RegistrationHandler` | `registerCandidate()`: validates input, locks the event row (`FOR UPDATE`), decides the outcome, finds or creates the Contact (through a Lead conversion, reusing an Account with the same company), checks the seats, creates one Opportunity, and keeps or closes Leads. The interest list creates a Closed Lost Opportunity with status Interest List |
| `EventController` | `getOpenEvents(visitPass)` (cacheable; needs the first-visit security check when Turnstile is on) feeds the event cards: active, open events in the next four months |
| Tests | One test class per area (events, seats, interest list, leads, accounts), 77 tests in all |

The classes are `without sharing` and pinned to **API version 62**, because on newer versions Salesforce blocked guest users from reading records even from `without sharing` code.

### Front end (LWC)

`registrationWizard` is one Lightning Web Component that runs the whole public site:

- Event page: intro, "This week" timeline, calendar picker, status filters with counts, search, ticket-stub cards
- Booking flow: details, work, how many seats (chair cards under an event banner), result ticket
- Profile pill with a menu (edit details, start over)
- Interest-list popup (a bottom sheet on phones)
- Remembers the visitor on their device (local storage for details, session storage for place in the visit), so a returning visitor goes straight to the seat count step
- Phone layout with no page scrollbar on the seat step, DM Sans font (stored as a static resource, since the site blocks outside fonts)

### Security

- Visitors are **guest users**. The guest profile has almost no access; the Apex does the safe work for them.
- Profiles: `Normal User` (attendee), `Event Approver` (read-only, can approve any event), `Event Organizer` (manages events, venues, bookings, leads, accounts).
- Permission sets: `Event Registration Access` and `Product2 Event Fields` give access to the custom fields on Product2 and Opportunity (and the Lead qualification fields); `Venue Seating Admin` covers admins.
- Approvals are submitted in the event owner's name, because guests cannot submit approvals.

## How the project grew

1. **Version 1.** Custom `Event__c` and `Registration__c`, seat flows, the VIP approval, leads, the public site, reports and profiles. Kept at commit `40ed2ce`.
2. **Seats simplified.** The seat map was removed; an event only has a maximum and a remaining number of seats, and the booking holds a seat count of 1 to 5.
3. **Standard objects.** Events moved to `Product2`, bookings to `Opportunity`, flows and the approval process were rebuilt on them, and the old Registration and Event flows were deleted.
4. **Apex rewritten** for the new objects, with the tests.
5. **Demo data, reports and dashboard** rebuilt on Product2 and Opportunity.
6. **Site redesign.** Calendar picker, profile menu, ticket-stub cards, timeline banner, and the chair-card seat step.

## Repository layout

```
force-app/main/default/   The whole Salesforce project, one deployable folder
  objects/                Product2, Opportunity, Venue fields and validation rules
                          (Event__c and Registration__c are the unused version 1 objects)
  classes/                Apex: RegistrationHandler, EventController and their tests
  flows/                  Product2_Init_Seats, sit_engine_on_opportunity, Opportunity_VIP_*, Opportunity_Event_Reminder_24h
  lwc/registrationWizard/ The public site component
  staticresources/        DM Sans font
  approvalProcesses/      Event_Request_Approval (Opportunity)
  workflows/              Field updates used by the approval process
  profiles/ permissionsets/ roles/ layouts/ tabs/ applications/ flexipages/
  reports/ dashboards/    Four reports and the dashboard
scripts/apex/demo/        Demo data loaders, run in order 0 to 3 (see its README.txt)
destructive/              Removal of the old seat objects from an org
docs/                     Documentation written during version 1 (see the note below)
_review/                  Files kept out of the deploy on purpose
```

## Deploy it yourself

Requires the Salesforce CLI (`sf`) and a Developer Edition org with Experience Cloud.

```bash
# 1. log in
sf org login web --alias event-org

# 2. check first without changing the org (optional), then deploy everything
sf project deploy validate -d force-app -o event-org
sf project deploy start -d force-app -o event-org

# 3. give your own user the field access, then create a Digital Experiences (LWR) site,
#    add the registrationWizard component to its home page, and publish
sf org assign permset -n Product2_Event_Fields -o event-org
sf community publish -n "Event Registration" -o event-org

# 4. load demo data, in order (0-wipe-demo-data.apex deletes the demo data, so only run it when you want a reset)
sf apex run -f scripts/apex/demo/1-people.apex -o event-org
sf apex run -f scripts/apex/demo/2-events-and-bookings.apex -o event-org
sf apex run -f scripts/apex/demo/3-interest-list.apex -o event-org
```

Replace placeholders before deploying: the org-wide sender address in the flows (`ahmadhaiwala3@gmail.com`), your org alias, and the demo approver user in the approval process (`demo.approver.c2b5685374@example.com`).

## Things I learned

- **Where a validation rule lives matters.** Put on the event, it blocked the flow's own seat update. On the booking it works.
- **Guests need explicit permission** on every new field, even in `without sharing` Apex.
- **Your own CLI user needs field access too.** After moving to standard objects, anonymous Apex could not see the new fields until a permission set was assigned.
- **A booking with a Confirmed status starts the seat flow.** For bulk loads, insert the bookings without the event and attach it afterwards, so seats are not taken twice.
- **A free Developer org has a daily email limit.** A large data load can use it up.
- **The Experience Builder keeps its own copy of components.** Publish from a fresh tab, or publish from the CLI.
- **Seat counts belong to flows, the lock belongs to Apex.** The lock stays until the transaction ends, so the Apex check and the flow update agree.
- **Deleting files from git does not delete them from the org.** Old flows had to be deactivated and their versions removed through the Tooling API.
- **Report types for Product2 are `ProductList`.** The name column is `NAME` and custom fields are `Product2.X__c`.

## Documentation

The files in [`docs/`](docs) (project documentation, manual build guide, demo guide, speech and study guide) were written for **version 1** and still describe `Event__c`, `Registration__c` and the seat map. Use this README and `scripts/apex/demo/README.txt` for version 2.