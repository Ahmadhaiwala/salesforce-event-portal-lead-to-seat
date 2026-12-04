# Event Registration Portal: study guide and Q&A, slide by slide

How to use this: read each slide's **talk track** out loud once, then the **technical details**, then cover the answers and try the **questions**. Everything here is taken from the org itself (names, formulas, values), so it is safe to quote.

> One honest note. If someone asks *how* you built it, say plainly what you used: a Salesforce Developer Edition org, the Salesforce CLI and VS Code, and an AI assistant to help generate and review code and XML. Then show that you understand each piece. That answer is true, and this guide is what lets you back it up.

---

## 0. Before the slides

### The 60-second pitch (say it in your own words)
"I built an event registration portal on Salesforce. Anyone can book a seat from a public website, no login. Salesforce checks the real seat count, takes the seat, records the person as a Lead, Contact and Opportunity, and sends the confirmation email by itself. If an event is full, important people can ask for a spot, and an approver decides. Nobody who wanted a seat is lost: they stay as open leads. Access is controlled with three profiles and a role hierarchy, and reports and a dashboard show demand. I used clicks (flows, rules, approvals) wherever they were enough, and Apex and an LWC only where clicks fall short."

### What's in the system (one line each)
| Piece | What it is |
|---|---|
| `Event__c` | Custom object: the event, its capacity, and live seats |
| `Registration__c` | Custom object: one person's booking for one event |
| `registrationWizard` | Lightning Web Component: the 3-screen booking form (plus a result screen) |
| `EventController` | Apex: lists open events with seat counts for the wizard |
| `RegistrationHandler` | Apex: decides the outcome of a submit and creates the records |
| `Block_When_Full` | Validation rule on Registration |
| Event Init Seats | Before-save flow: sets Remaining Seats = Max Seats |
| Seat Engine (`sit_engine`) | After-save flow: seat minus 1, Opportunity Closed Won, Email A |
| Event Reminder 24h | Scheduled flow: Email B the day before |
| VIP Prep / VIP Auto Submit / VIP Outcome | Three flows around the approval |
| VIP Request | The approval process |
| 3 profiles + 3 roles | Event Organizer, Event Approver, Normal User |
| 4 reports + 1 dashboard | Demand reporting |
| Experience Cloud site | The public site (LWR), path `/vforcesite`, status Live |

### Words you must be able to define
- **Org**: your own Salesforce environment (Developer Edition here). **Multi-tenant**: many customers share one platform; each is walled off by an Org ID.
- **Object / field / record**: table / column / row. **Custom** objects end in `__c`; **`__r`** follows a relationship to the parent's fields (`Event__r.Name`).
- **Lookup**: loose link, child survives if parent is deleted. **Master-Detail**: tight link, child is deleted with the parent, inherits its sharing, and allows roll-ups.
- **Roll-up summary**: a field on the parent that counts or sums its children. Only possible on Master-Detail.
- **Flow**: a visual automation. **Before-save**: edits only the record being saved. **After-save**: can touch other records and send email.
- **Apex**: Salesforce's Java-like language. **LWC**: Lightning Web Components, the UI framework (HTML, JavaScript, CSS).
- **Governor limits**: hard per-transaction limits (queries, updates, CPU) that keep one customer from hogging the shared platform.
- **Profile**: what a user can do (objects, fields, tabs, apps). **Role**: whose records a user sees through the hierarchy. **OWD**: org-wide default, the baseline record visibility.
- **Transaction**: everything caused by one save; it succeeds or fails as a whole.

### Numbers worth remembering
- 2 custom objects, 7 Event fields, 6 Registration fields.
- 6 automations on the objects: 3 on seats/email (Event Init Seats, Seat Engine, Reminder) and 3 around the approval (VIP Prep, VIP Auto Submit, VIP Outcome), plus the approval process.
- 3 profiles, 3 roles, 4 reports, 1 dashboard.
- Demo data: 15 events and 314 registrations (291 Confirmed, 14 Pending, 5 Approved, 4 Rejected), 17 open leads.
- Tests: 19 Apex tests passing in three classes (EventControllerTest 2, RegistrationHandlerTest 10, RegistrationHandlerLeadTest 7).
- Salesforce licences: 4 in total.

---

## Slide 1. Title and the four needs

### Talk track
"This is the Event Registration Portal. The problem is simple: events have a fixed number of seats. Four needs shaped the build. One, never overbook, even when two people book at the same moment. Two, a VIP path: when an event is full, important guests can ask for a spot and someone decides. Three, remember interest: everyone who wanted a seat is kept, including the ones turned away. Four, timely emails: confirmation, decision, and a reminder the day before."

### Technical details
- Built on Salesforce **Developer Edition**. Most logic is declarative (clicks): objects, fields, a validation rule, flows, an approval process, profiles, roles, reports. Code is limited to two Apex classes (`EventController`, `RegistrationHandler`) and one LWC (`registrationWizard`).
- **Why this split:** clicks are faster to build, easier for an admin to maintain, and don't need test classes. Code is used where clicks can't do the job: row locking, lead conversion with custom duplicate handling, and a custom multi-screen UI.
- The need to **stop overbooking** is solved in three layers: the live seat count, a row lock in Apex, and a validation rule as a backstop.
- The need to **remember interest** is why every outcome creates an Opportunity and why people without a seat keep an open Lead.

### Likely questions
**Q: What is Salesforce, in one sentence?**
A cloud CRM and application platform. You rent it over the internet, and you can build your own apps on top of it with clicks and code.

**Q: Why Salesforce and not a normal web app (Java, Node, Spring)?**
Servers, database, login, security, sharing, reports and email are already there. I built objects, rules, approvals and dashboards by configuration instead of writing and hosting them. The equivalent custom build would take much longer and need maintaining.

**Q: What does "clicks before code" mean?**
Use declarative tools (flows, validation rules, approvals) first, because they are quicker, safer and upgrade automatically. Write code only when a tool can't do it.

**Q: What would have needed code, and why?**
Locking the event row so two people can't take the last seat (`FOR UPDATE`), converting a Lead with controlled duplicate behavior, and a custom 3-screen form for a public site.

**Q: Is this a real production system?**
No. It's a working build in a Developer Edition org with demo data. Production would add things like a sandbox, deployment pipeline, monitoring, spam protection on the public form and stricter sharing.

**Q: What does multi-tenant mean and why does it matter here?**
Many companies share one platform and one set of servers, isolated by Org ID. It's why there are **governor limits**: one customer's code can't use up everyone's resources. It also means upgrades arrive three times a year automatically.

**Q: Who are the users of the system?**
Three groups. Attendees (the public, or a Normal User), Event Organizers who run events, and Event Approvers who decide VIP requests.

---

## Slide 2. How a booking works (three outcomes)

### Talk track
"The visitor fills the wizard: three screens, then Submit. That calls an Apex method, `registerCandidate`. It locks the event, reads the real seat count, finds or creates the person, always creates an Opportunity, and then one of three things happens. Seat free: the registration is Confirmed, and a flow takes the seat, marks the deal won, and sends Email A. Full with special requests on: the registration is Pending Approval. Full without special requests: no registration, but the Opportunity is saved as Closed Lost so we still count the demand. In the last two cases the person also stays as an open Lead for follow-up."

### Technical details (what the Apex actually does, in order)
`RegistrationHandler.registerCandidate(CandidateInput input)` is `@AuraEnabled`, in a `public without sharing class`, pinned to API version 62.
1. **Validate** first name, last name, email and event are present; otherwise throw a friendly `AuraHandledException`.
2. **Normalise** the email to lower case and trim it, so `Riya@X.com` and `riya@x.com` are the same person.
3. **Lock and read the event:** `SELECT ... FROM Event__c WHERE Id = :eventId FOR UPDATE`. The row stays locked until the transaction ends.
4. **Event must be Open**, else "This event is no longer open."
5. **Decide:** `seatFree = Remaining_Seats__c > 0`; `special = Allow_Special_Requests__c`.
6. **Find or create the person:**
   - a Contact with that email → reuse it;
   - else an unconverted Lead with that email → convert it;
   - else create a Lead (the wizard asks "Individual or Company"; Individual gives a personal Account named `<First> <Last> (Individual)` that is never shared, Company uses the typed company and reuses an existing Account of that name), then **convert** it with `Database.LeadConvert`, `setDoNotCreateOpportunity(true)` and the org's converted lead status. That creates the Account and Contact.
7. **Already registered?** If this Contact already has a registration for this event in Confirmed, Pending Approval or Approved, return `ALREADY` and do nothing. A **Rejected** one does not block a new request.
8. **Update the Contact** with the latest phone, title, qualification and years of experience.
9. **Always create an Opportunity:** name `<Person> - <Event>`, `CloseDate` = event date, `StageName` = Closed Lost if turned away, otherwise Prospecting. Then an **Opportunity Contact Role** (Role = Attendee, primary).
10. **Registration:** turned away → return `FULL`, no registration. Otherwise insert it as **Confirmed** (seat free) or **Pending Approval**.
11. **New lead behavior:** for Pending and turned-away, `ensureOpenLead` creates an open Lead (Status Open - Not Contacted, Source Web, with the reason). For Confirmed, `closeOpenLeads` closes any earlier open lead for that email.

What the flows do after the insert (the Apex does **not** change seats):
- Confirmed insert → **Seat Engine** flow: seat minus 1, Opportunity Closed Won, Email A.
- Pending insert → **VIP Prep** and **VIP Auto Submit** flows start the approval (slide 5).

### Likely questions
**Q: Two people click Submit for the last seat at the same time. What happens?**
The first transaction locks the event row with `FOR UPDATE`. The second one waits (Salesforce waits up to about 10 seconds for a row lock). When the first commits, the Seat Engine flow has already lowered Remaining Seats to 0 inside that same transaction. The second then reads 0 and takes the "full" path. So nobody gets a seat that doesn't exist.

**Q: Why lock in Apex when you have a validation rule?**
The validation rule is a backstop that blocks a new registration on a full event. It doesn't *serialize* two concurrent bookings. The lock does, and it also makes the decision (Confirmed vs Pending vs Full) on the true count.

**Q: Why not just a Screen Flow instead of Apex?**
A flow can't lock a row for update, and I needed lead conversion with controlled duplicate handling plus several decisions in one transaction. A guest user also has very restricted access, which is easier to control in one Apex class.

**Q: Why create an Opportunity even for a full event?**
Demand is valuable. A Closed Lost opportunity on a full event is a record that someone wanted a seat, which is what the capacity-vs-demand reporting and the lead follow-up rely on.

**Q: Why a Lead first, instead of creating a Contact directly?**
A Lead is an unqualified prospect, which is what a stranger on a public site is. Converting a lead creates an Account and Contact in one step and keeps the standard CRM history. It's also where the org's duplicate rules apply.

**Q: Where is the seat actually decremented?**
In the **Seat Engine flow**, not in Apex. Apex only inserts a Confirmed registration; the flow fires on that create and subtracts one (never below 0).

**Q: What if the same person registers twice for the same event?**
Step 7 stops it: the Apex returns `ALREADY` with the existing registration number, and no second seat, registration or Opportunity is created.

**Q: What if someone was rejected and asks again?**
Allowed. A Rejected registration doesn't count as "already registered". I tested it (`rejectedPersonCanRequestAgain`).

**Q: What is `AuraHandledException` and why use it?**
An exception whose message is shown to the user as-is. Any other exception shows a generic "script-thrown exception". I also call `setMessage` so the exact text reaches the screen.

**Q: What are `saveDespiteDuplicates` and `DuplicateRuleHeader.allowSave`?**
The org's standard duplicate rules are "Allow + Alert". From the UI an alert is a warning; from Apex it is treated as an error unless you say "save anyway". Because the code already de-duplicates by email, a same-name person with a different email is meant to be new, so it saves despite the alert.

**Q: Why is the class `without sharing`?**
So the public site's guest user can find existing Contacts and Leads by email and create records. It is acceptable because the class only accepts the wizard's fields, validates them itself and returns only an outcome message.

**Q: What if the email can't be sent?**
The Seat Engine flow has a **fault path** on the email step that records the error instead of failing, so the booking and the seat change are kept. The email problem is logged.

**Q: What's the difference between the three outcomes in data terms?**
Booked: Registration Confirmed, seat minus 1, Opportunity Closed Won, Email A, no open lead. Pending: Registration Pending Approval, no seat yet, Opportunity open, open lead. Full: no registration, Opportunity Closed Lost, open lead.

### If they push further
- **Bulk safety:** `registerCandidate` handles one person per call, so it isn't bulk. The flows around it are bulk-safe because Salesforce batches record-triggered flows.
- **Transaction:** everything in one submit is one transaction. If any step fails, the whole thing rolls back, so you never get a Contact with no registration.
- **Limit exposure:** a handful of queries and DML per submit, far below the limits (100 queries and 150 DML per transaction).

---

## Slide 3. Data model

### Talk track
"There are two custom objects. An Event has a start date, max seats, remaining seats, a status, and a checkbox for special requests. A Registration belongs to one Event through a Master-Detail relationship, and also points to the Contact (who is coming), the Opportunity (the deal) and the Event Owner. The Event has a roll-up called Total Registrations that counts Confirmed and Approved bookings. On the right is how a person connects: a Lead converts into an Account and a Contact, the Account has Opportunities, and our Registration ties it all together."

### Technical details
**Event__c**
| Field | Type | Notes |
|---|---|---|
| Name | Text | Event name |
| Start_Date__c | Date/Time, required | Used for the 4-month window and reminders |
| Max_Seats__c | Number, required | Capacity |
| Remaining_Seats__c | Number (6, 0), not required | Maintained by flows. Set from Max on create |
| Status__c | Picklist: Open, Closed | Only Open events show on the site |
| Allow_Special_Requests__c | Checkbox | The VIP switch |
| Total_Registrations__c | Roll-up (COUNT) | **Filter: Status is Confirmed or Approved.** Pending and Rejected are not counted |

**Registration__c**
| Field | Type | Notes |
|---|---|---|
| Name | Auto Number `REG-{0000}` | The booking reference |
| Event__c | **Master-Detail** to Event | Relationship name `Registrations`; not reparentable |
| Contact__c | Lookup | The person |
| Opportunity__c | Lookup | The deal (Won / Open / Lost) |
| Status__c | Picklist | Confirmed, Pending Approval, Approved, Rejected |
| Event_Owner__c | Lookup to User | Set by the VIP Prep flow; the approver field |

**Sharing:** Event, Contact, Account and Opportunity are Public Read/Write; Lead is Public Read/Write/Transfer; Registration is **Controlled by Parent** (it has no sharing of its own).

**Standard objects in the diagram:** a **Lead** is a new person. **Lead conversion** creates an **Account** and a **Contact** (and optionally an Opportunity). An Account has many Contacts and Opportunities. **Opportunity Contact Role** is the junction that says which Contact an Opportunity is about; the Apex sets Role = Attendee.

### Likely questions
**Q: Why Master-Detail and not Lookup between Registration and Event?**
Three reasons. A registration can't exist without its event, so cascade delete is right. Only Master-Detail allows a **roll-up summary** (Total Registrations). And the registration inherits the event's sharing, so there's one place to control access.

**Q: What is a roll-up summary and what are its limits?**
A field on the parent that COUNTs, SUMs, or takes the MIN or MAX of its children, kept up to date automatically. It only works on Master-Detail children. There is a cap of roughly 25 per object by default. Operations are COUNT, SUM, MIN and MAX only.

**Q: Why does Total Registrations count only Confirmed and Approved?**
Because that's who is actually coming. Pending and Rejected people don't hold a seat. It also means the roll-up can exceed Max Seats only when VIPs are approved over capacity.

**Q: Why is Remaining Seats a plain Number and not a formula?**
Flows must write to it. A formula or roll-up field is read-only. A formula such as `Max - Total` would also break the day someone is approved over capacity.

**Q: Why isn't Remaining Seats required?**
A flow fills it during the save (`Event Init Seats`), so the admin only types Max Seats. Making it required would force the admin to type it and defeat the point.

**Q: What's the difference between `__c` and `__r`?**
`Event__c` is the field holding the parent's Id. `Event__r` is the relationship that follows that link so you can read the parent's fields, for example `Event__r.Remaining_Seats__c`.

**Q: What does Master-Detail do on delete?**
Deleting an Event deletes all its Registrations. With a Lookup the child would survive.

**Q: How many Master-Detail relationships can an object have?**
Up to two. Registration only uses one here, though it is a natural junction between events and contacts.

**Q: Why does Registration have no owner?**
A detail record in a Master-Detail relationship has no owner of its own; it takes the parent's. That's why `Event_Owner__c` exists as a separate field: the approval needs a user field on the record.

**Q: What is a junction object?**
An object that sits between two others to model many-to-many. Opportunity Contact Role is one. Registration is effectively one between people and events.

**Q: I deployed fields from XML and nobody could see them. Why?**
Fields deployed from metadata get **no field-level security** by default, so they're invisible, even to admins, until a profile or permission set grants access. Fields created in the UI show a security step that ticks it for you.

### If they push further
- **Standard vs custom objects:** use standard objects (Lead, Contact, Account, Opportunity) when they fit, because they carry free features (conversion, reports, history).
- **Why not store the person's name on Registration?** It would duplicate the Contact and go stale. The Contact is the single source of truth.

---

## Slide 4. Rules and flows

### Talk track
"A validation rule called Block_When_Full stops a new registration when the event has no seats and special requests are off. Duplicate management stops the same person being created twice. Then three flows run the seats and reminders. Event Init Seats copies Max Seats into Remaining Seats when an event is created. Seat Engine runs when a Confirmed registration is created: it takes a seat, marks the Opportunity Closed Won and sends Email A. A scheduled flow sends Email B the day before. The strip at the bottom is the order Salesforce runs all of this in on every save."

### Technical details
**Validation rule `Block_When_Full` (on Registration):**
```
ISNEW()
&& Event__r.Remaining_Seats__c <= 0
&& Event__r.Allow_Special_Requests__c = FALSE
```
Message: "Sorry - this event is full. Please choose another upcoming event!" shown on the Event field. It fires when the formula is **TRUE**.
- `ISNEW()` limits it to creation, so old bookings on a now-full event can still be edited.
- Special requests ON lets the save through so the VIP path can take over.
- **Lesson:** it lives on **Registration**. On Event it blocked the flow's own update to 0 seats, so the last seat could never be booked.

**Duplicate management:**
- A **matching rule** defines "same person" (compare by email, exact match; blank emails never match). A **duplicate rule** says what to do on a match (allow, alert, report, or block).
- State of the org: the **standard** Account, Contact and Lead duplicate rules are active. A custom "Email Matching on Lead" rule exists but is **inactive**. The Apex de-duplicates by email itself, so a same-name person with a different email is treated as new.

**Flows (record-triggered or scheduled):**
| Flow | Type | Trigger | What it does |
|---|---|---|---|
| Event Init Seats | Before-save | Event **created** | Remaining Seats = Max Seats, inside the same save |
| Seat Engine (`sit_engine`, v3) | After-save | Registration **created**, Status = Confirmed | `fxNewSeats = MAX(Remaining - 1, 0)` → update Event → **Has Opportunity?** → Opportunity Closed Won → **Send Email A**. Email step has a fault path (logs the error) |
| Event Reminder 24h (v4 active) | Scheduled | Daily 8:00 AM IST (02:30 UTC) | For Confirmed or Approved registrations: is the event date tomorrow, is the event Open, is there an email → **Email B** |

Email details: the flows send with the standard `emailSimple` action from the verified **org-wide address "Event Team"**, logged against the registration (`logEmailOnSend`). The reminder has a newer **draft (v5)** that isn't activated, so the active v4 is what runs.

**Order of execution on every save (the strip on the slide):** before-save flows → validation rules → duplicate rules → save (not committed) → after-save flows → roll-up recalculation → commit → emails go out. One save is one transaction.

### Likely questions
**Q: Before-save or after-save: how did you choose?**
Event Init Seats only changes the record being saved, so it is **before-save**: faster, no extra save, no Id needed. Seat Engine changes *other* records (Event, Opportunity) and sends email, so it must be **after-save**.

**Q: How do you stop a flow running twice for one registration?**
Seat Engine triggers on **create only**, not on every edit. VIP Outcome uses a formula with `ISCHANGED(Status)`. So an edit never takes a second seat.

**Q: Why `MAX(Remaining - 1, 0)`?**
The seat count must never go below zero, even if two things race or an approval lands on a full event.

**Q: What does the validation rule do and why did you put it on Registration?**
It blocks the save on a full event with no special requests. It must sit on the object whose save you want to stop. On Event it also blocked the flow's own update that sets seats to 0.

**Q: What happens when someone edits an old registration on a full event?**
`ISNEW()` means the rule doesn't fire, so the edit is allowed.

**Q: Validation rule vs flow: when use which?**
A validation rule *prevents* a bad save with a message. A flow *does* something after or during a save. I use the rule to protect data and flows to react.

**Q: What are the types of flow?**
Screen Flow (has a UI), Record-Triggered (runs on create/update/delete), Autolaunched (called by something else), Scheduled (runs on a timetable). I used record-triggered and scheduled.

**Q: How does the scheduled flow find tomorrow's events?**
It runs daily on Registration records that are Confirmed or Approved, then a decision checks that the event's start date equals today plus one day, the event is Open and the Contact has an email.

**Q: What time does it run, and what time zone?**
8:00 AM India time (the org time zone is Asia/Kolkata), which is 02:30 UTC.

**Q: Why the order-of-execution slide? Why does it matter?**
It explains behavior. Before-save flows run before validation, so they can fix a field before the rule checks it. Validation runs before duplicate rules. After-save flows run after the record has an Id. Roll-ups recalculate after that, and emails only go out at commit, so a rolled-back save never sends one.

**Q: Do flows respect the user's permissions?**
Record-triggered flows run in **system context**, so they can update fields the user can't edit. That's why Remaining Seats can be read-only for everyone yet still change.

**Q: What are governor limits for flows?**
They share the transaction's limits (for example 100 queries, 150 DML statements). Flows are bulkified by the platform, so loading 200 records doesn't run 200 separate interviews against the limits.

**Q: Why Flow and not Process Builder or Workflow Rules?**
Those are retired for new work. Flow is the supported, single automation tool.

**Q: Why is one duplicate rule inactive? Is that a problem?**
The custom email rule is switched off; the standard rules are on and the Apex already de-duplicates by email. If asked, say the code is the main control and the rule is a second layer you can turn back on.

### If they push further
- **Fault paths:** the email actions have fault connectors so a mail failure doesn't undo the booking.
- **Versions:** each save of a flow creates a version; only one is active. A draft isn't running.
- **Debugging:** Flow Builder's Debug button, or the flow interview error emails.

---

## Slide 5. VIP approval

### Talk track
"When an event is full but accepts special requests, the registration is created as Pending Approval. Four pieces turn that into a decision. VIP Prep copies the event's owner onto the request. Auto Submit sends it into the approval process. The VIP Request approval process lets the Event Owner or the Event Approver decide. When the status changes, VIP Outcome runs: if approved it takes a seat, marks the deal won, closes the person's open lead and sends Email C; if rejected, the deal is Closed Lost and Email D goes out. The Event Approver can decide any event; the owner decides their own."

### Technical details
| Piece | Type | Details |
|---|---|---|
| **VIP Prep** | Before-save flow, create and update | When Status = Pending Approval: `Event_Owner__c = Event__r.OwnerId` |
| **VIP Auto Submit** | After-save flow, create | When Status = Pending Approval: standard **Submit** action for process `VIP_Request`, submitter = `Event_Owner__c`, comment "Special request: the event is full." Fault path logs the error |
| **VIP Request** | Approval process | Entry: Status equals Pending Approval. One step, **Event Owner or Approver Review**: approvers = related user field `Event_Owner__c` **plus** the named user Demo Event Approver; *first response wins*. Recall allowed. Record editability: admin only while pending. Final approval action: field update **Set_Approved**; final rejection: **Set_Rejected** |
| **VIP Outcome** | After-save flow, update | Start formula `ISCHANGED(Status) && Status is Approved or Rejected`. **Approved:** Take Seat (`MAX(Remaining-1,0)`) → Close Open Leads → Opportunity Closed Won → Email C. **Rejected:** Opportunity Closed Lost → Email D (the lead stays open) |

**Why four pieces (the slide's point):** an approval can only route to a **user field on the record itself**; it **never starts on its own** (something has to submit it); and its field updates **can't change other records**. Each flow fills one of those gaps: Prep creates the user field, Auto Submit starts the approval, Outcome updates the Event, Opportunity and Lead.

**Visitors can't submit approvals**, so Auto Submit names the Event Owner as the submitter.

### Likely questions
**Q: Why can't the approval process just do everything?**
It can route to a user (or queue, or a user field on the record), and it can update fields on the record being approved. It can't start itself and can't update other objects. So the seat count, Opportunity and email need a flow.

**Q: Why does the Registration need an `Event_Owner__c` field?**
The approval's "related user" approver type must be a user field **on the record being approved**. Registration is a Master-Detail child with no owner, so the Prep flow copies the event's owner onto it.

**Q: Who can approve, and how did you let one approver cover all events?**
The Event Owner approves requests for their own events. I added the **Event Approver** user as a named approver on the same step, so every new request goes to both and the first response wins. Salesforce doesn't allow role- or group-based approvers, so approvers are added by name.

**Q: What about requests that were pending before you added the approver?**
They keep their original approver, the event owner. The change applies to new requests.

**Q: How does an approval end up changing the seat count?**
Approve → the approval's field update sets Status = Approved → that is a save → VIP Outcome starts because the Status *changed* to Approved → Take Seat runs.

**Q: Why `ISCHANGED(Status)`?**
So only the moment of decision triggers it. A later edit of the same record can't take a second seat.

**Q: Can a VIP go over capacity?**
Yes, intentionally. A VIP request exists because the event is full. The seat counter is floored at 0, so it never shows negative, while Total Registrations can exceed Max Seats (for example AI Masterclass is 64 of 60).

**Q: What does the approver see and do?**
They get an approval request; they open the registration and use **Approve** or **Reject** in the Approval History. They need Read access only. The profile is read-only, because approving doesn't need Edit.

**Q: Why can a read-only user approve?**
Approving is an action the approval process performs, not a user edit. The process updates the status itself. The record is also locked to editing while pending (admin only).

**Q: Where do the emails come from?**
The flows use the verified org-wide address "Event Team". Email C goes on approval, Email D on rejection.

**Q: What is a delegated approver and recall?**
A delegate is someone the approver names to act for them. **Recall** lets the submitter withdraw a pending request. Recall is enabled on this process.

**Q: What if two people approve?**
The step is set to first response, so the first decision completes the step. Unanimous approval would need every named approver.

**Q: What happens to the lead on approval or rejection?**
Approved: the open lead is closed (Closed - Not Converted) because they now have a seat. Rejected: the lead stays open for follow-up.

### If they push further
- **Items to Approve** is a Home page component; since Home was removed from the app, approvers use the registration's Approval History.
- **Approval emails** to approvers depend on each user's notification setting.

---

## Slide 6. Access control: profiles, roles, users

### Talk track
"There are three profiles. The Event Organizer creates and edits events, manages leads, has full control of registrations, can change seat counts, and approves requests for events they own. The Event Approver is strictly read-only on events and registrations, sees only Events, Registrations and the Wizard, and can approve any event. The Normal User is an attendee: reads events and can book, mainly through the wizard. All three open only the Event Registration app and see only their own tabs. Roles are a hierarchy: Organizer on top, then Approver, then Attendee. Profiles control what you can do; roles control whose records you see."

### Technical details
| | Event Organizer | Event Approver | Normal User |
|---|---|---|---|
| Event | Create, Read, Edit (no Delete) | Read | Read |
| Registration | Create, Read, Edit, Delete | Read only | Create, Read |
| Lead | Create, Read, Edit, Delete | none | none |
| Seat counts | Editable | Read only | Read only |
| Approvals | Events they own | Any event | none |
| Tabs | Events, Registrations, Wizard, Leads, Reports, Dashboards | Events, Registrations, Wizard | Events, Registrations, Wizard |
| App | Event Registration only (all three) | | |

- All three are **custom profiles on the Salesforce licence**. No View All or Modify All on any object. Fields on Event and Registration are read-only except where noted. About 340 other tabs are explicitly **hidden**, because a new profile switches many standard tabs on by default; only the Event Registration app is visible.
- **Roles:** `Event Organizer` (under CEO) → `Event Approver` → `Event Attendee`. Contact, Opportunity and Case access on the roles is set to Edit because Salesforce won't let a role be lower than the org default.
- **Demo users:** Demo Event Organizer, Demo Event Approver; Demo Attendee is inactive (the org has only **4 Salesforce licences**).
- **Wizard for non-admins:** the wizard's Apex is `without sharing` and runs in system mode, so a Normal User (no Lead/Contact/Opportunity access) can still book; the Apex creates those records on their behalf. Both Apex classes are granted on the profile.
- **Security model (the "onion"):** org-wide defaults (baseline) → role hierarchy and sharing rules (open up) → profiles (objects, fields, tabs, apps) → permission sets (extra).

### Likely questions
**Q: Profile vs role vs permission set: explain.**
A **profile** says what a user can *do* (object permissions, field access, tabs, apps); every user has exactly one. A **role** controls whose *records* they can see through the hierarchy. A **permission set** adds extra permissions on top and never removes any.

**Q: What is the org-wide default for these objects?**
Event, Contact, Account and Opportunity are Public Read/Write; Lead is Public Read/Write/Transfer; Registration is Controlled by Parent, so it follows the Event.

**Q: Why can the Approver approve but not edit?**
Approval is performed by the approval process. The user only needs Read on the record and to be a named approver. Edit is not needed.

**Q: Can the Normal User see only their own registrations?**
Not with a profile. A profile controls objects, not which rows. Registration is Master-Detail, so it follows the Event, and events are public read/write. To limit people to their own rows you'd change the design (a lookup instead of Master-Detail, private sharing on Registration and a sharing rule, or an Experience Cloud user with a portal licence).

**Q: Why are Remaining Seats and Event Owner read-only for users?**
Flows maintain them, and flows run in system context so they can still update them. Letting people type over them would break booking and approval routing. Only the Organizer may edit Remaining Seats.

**Q: Why hide ~340 tabs?**
A new profile gets many standard tabs on by default. They would be empty or confusing, so I hid everything except the tabs each role needs.

**Q: Why did you use profiles and not permission sets?**
It was the requirement: three distinct job profiles. In general Salesforce recommends a minimal profile plus permission sets, which is more flexible. I'd say that as the production improvement.

**Q: Why not the Salesforce Platform licence for the approver (it has 6 free seats)?**
I tried it. That licence switches on about 47 system permissions (API access, Setup access, report export, task and event editing) and create/edit/delete on about 25 standard objects by default. That broke "can't create or update anything", so I used the Salesforce licence and freed a seat instead.

**Q: What does "hidden tab" really do?**
It removes it from the menu, not just leaves it empty. Tab visibility plus object permission decide what appears.

**Q: What is Login As?**
An admin feature to open the app as a user to test their view, once "Administrators Can Log in as Any User" is switched on in Login Access Policies.

**Q: What is field-level security?**
Per-field read or edit rights for each profile or permission set. It is separate from object permission, and it's why deployed fields stayed invisible until granted.

**Q: What does the role hierarchy actually change here?**
Little, because most objects are already public. It starts to matter if you make Events or Leads Private: then people higher up see records owned by people below.

**Q: What is the difference between View All and Modify All?**
They give read, or read-and-edit-and-delete, on *all* records of an object regardless of sharing. None of these profiles has them. An existing permission set `Event_Registration_Access` grants Modify All, so it must not be given to these users.

### If they push further
- **Least privilege:** each profile has only what its job needs; the Approver is the strictest.
- **Testing:** I read each profile's access back from the org (object, field, tab, app and class access) and used the record-access check to confirm the Organizer can read and edit events but not delete.

---

## Slide 7. Going public and live demo

### Talk track
"Visitors aren't logged in, so every visitor is the site's guest user, and a guest starts with almost no access. Each step unlocked one part of the journey: the site is public and published; the guest profile can read events and run the Apex; the Apex runs 'without sharing' so it can read records; approvals are submitted as the Event Owner because guests can't submit them; and emails come from a verified 'Event Team' address. The mock-up shows the wizard's third screen: open seats, a full event that accepts requests, and a full event that doesn't. In the demo I book a seat with no login, Remaining Seats drops by one, the Opportunity turns Closed Won, and the email arrives."

### Technical details
- **The site:** Experience Cloud, template **Build Your Own (LWR)**; site name Event Registration; URL path `/vforcesite`; status **Live**. The wizard component is placed on a site page; its meta file exposes it to `lightningCommunity__Page`.
- **Guest profile:** "Event Registration Profile" on the **Guest User License**. It has access to `EventController` and read-only field access for Remaining Seats.
- **`EventController.getOpenEvents()`** is `@AuraEnabled(cacheable=true)` and `without sharing`. It returns Open events starting in the next **4 months**, ordered by start date, with only non-sensitive fields: id, name, date, seats left, allow-special. Each is given a state: `OPEN` (seats left > 0, label "N seats left"), `REQUEST` (full and special on, "Full - request a spot"), `FULL` ("Full").
- **API version pin:** both classes are pinned to **API 62**. On API 68 Salesforce blocked guest users from reading records even in `without sharing` code (tested as the real guest user).
- **Wizard (LWC):** steps are Your details → Your work → Choose event → result. `@wire(getOpenEvents)` loads the cards; `refreshApex` reloads seat counts after submitting; `lightning-input` `reportValidity()` validates each screen; a card for a `FULL` event can't be selected; a `FULL` outcome clears the choice and shows a warning; any error is shown **inline as well as a toast**, because toasts don't display on LWR sites.
- **Approvals:** a guest can't submit approvals, so VIP Auto Submit names `Event_Owner__c` as the submitter.
- **Email:** flows send from the org-wide address **Event Team**, which is verified, so guests aren't the sender.

### Likely questions
**Q: What is a guest user?**
The built-in, license-limited user that represents every unauthenticated visitor to a public Experience Cloud site. It has almost no access by default.

**Q: Isn't `without sharing` on a public site dangerous?**
It can be. It's acceptable here because the class only returns Open events and non-sensitive fields, only accepts the wizard's fields, validates them itself, and returns only an outcome. A hardened production version would add spam protection (CAPTCHA) and rate limiting.

**Q: What is the difference between `with sharing` and `without sharing`?**
`with sharing` makes the code respect the running user's record visibility; `without sharing` ignores it. Object and field permissions are a separate topic: Apex runs in system mode for those unless you ask otherwise (for example `WITH USER_MODE`).

**Q: Why pin the Apex to API 62?**
It was a real bug. On API 68 a guest user couldn't read records even from `without sharing` Apex. Pinning the class to 62 made the site work. It's a known Salesforce guest-user security tightening.

**Q: What does `cacheable=true` mean?**
The method is read-only (no DML), and its result can be cached on the client. It's required to use `@wire`. After a booking I call `refreshApex` so the seat counts update.

**Q: What is `@wire`?**
A way for an LWC to call Apex or a data service reactively: Salesforce calls it, and re-renders the component when data arrives or changes.

**Q: Why show errors inline as well as a toast?**
Toasts don't show on LWR Experience sites, so a visitor would never see an error. Inline text always shows.

**Q: How do the seat counts reach the public page?**
`getOpenEvents` queries `Remaining_Seats__c` and computes a state and label for each event; the LWC renders cards from that.

**Q: Why only the next 4 months?**
To keep the list relevant and short. The query filters on `Start_Date__c` between now and four months ahead, status Open.

**Q: What happens if two visitors book the last seat in the demo?**
The Apex row lock serializes them; the second sees the event full and gets the "full" or "request a spot" outcome.

**Q: What if the visitor already registered?**
The wizard shows "You are already registered ..." with the registration number and creates nothing new.

**Q: Why do emails come from "Event Team" and not the visitor or user?**
A guest has no mailbox to send from. An org-wide address that has been verified is the supported sender for system emails.

**Q: What is LWR?**
Lightning Web Runtime: the fast, modern Experience Cloud template. It uses LWC only (no Aura).

**Q: What breaks if the Experience site is not Live?**
Visitors can't reach it. It's published and Live.

### Demo script (30 seconds)
1. Open the public site; point at the three cards (2 seats left, full-request, full).
2. Fill the details, pick an open event, Submit. Say "no login".
3. Show Remaining Seats go down by one on the Event.
4. Show the registration (Confirmed) and its Opportunity (Closed Won).
5. Show the email "You're booked!" from Event Team.
6. For VIP: pick a full event with requests on; show the registration Pending Approval; approve as the Event Approver and show Email C.

---

## Slide 8. Reports and dashboard

### Talk track
"For the organiser I built four reports and a dashboard. Events Total Count shows 15 events by status. Registrations Total Count shows 314 registrations by status. Registrations per Event is a matrix of events down and statuses across. Capacity vs Bookings puts seats next to bookings with a Fill percentage, where above 100% means oversubscribed. The dashboard has the key numbers, a donut of registrations by status, and a bar chart of capacity against bookings. Leads: 17 open leads, so the people who didn't get a seat stay visible."

### Technical details
- Folders: **Event Registration Reports** and **Event Registration Dashboards**.
- **Report types:** Events (custom object report type) and **Events with Registrations** (created automatically because Registration is a Master-Detail child). Child fields such as Registration Status come from the second type.
- **Reports:** Events Total Count (Summary, grouped by Status); Registrations Total Count (Summary, grouped by Status); Registrations per Event (**Matrix**: Event down, Status across); Capacity vs Bookings (Summary by event, with sums of Max Seats, Total Registrations and Remaining Seats, and a custom summary formula **Fill % = Total Registrations (sum) / Max Seats (sum)**).
- **Dashboard** "Event Demand Dashboard": two Metric tiles (total events, total registrations), a Donut (registrations by status), a Column chart (capacity vs bookings) and a stacked bar (registrations per event by status). Running user: **the logged-in user**, so each viewer sees only what their own access allows. It needs a **Refresh** on first open.
- The slide shows a **mock-up** of the dashboard for clarity (it adds an Open leads tile and one combined bar chart). The real dashboard has **five components**: Total Events, Total Registrations, Registrations by Status (donut), Capacity vs Bookings (columns) and Registrations per Event (stacked bar). If asked, say the slide is illustrative and open the real one.
- Numbers on the slide are a snapshot from the demo data.
- **Why the totals differ:** the roll-up field *Total Registrations* counts Confirmed and Approved only (for example AI Masterclass 64), while the registration reports count every status (314 in total).
- **Leads:** the Leads tab uses the list view **All Open Leads**. Converted leads are hidden from lists; the open leads are the people who didn't get a seat.

### Likely questions
**Q: What is a report type and why does it matter?**
It defines which objects and fields a report can use, and how they relate (for example "Events with Registrations" lets you report on parent and child together). A report can only use fields available in its type.

**Q: Summary vs Matrix vs Tabular vs Joined?**
Tabular is a simple list. Summary groups rows and shows subtotals. Matrix groups by rows *and* columns like a pivot table. Joined shows several report blocks side by side.

**Q: What is a custom summary formula?**
A calculated column evaluated per group, here Fill % = sum of Total Registrations divided by sum of Max Seats. Above 100% means oversubscribed.

**Q: Why does the report show events with no registrations in one report but not the other?**
"Events with Registrations" is an inner join, so events with zero registrations are left out. Capacity vs Bookings uses the Events type, so all events appear.

**Q: Reports vs dashboards?**
A report is a table of data. A dashboard shows up to many report-based charts and numbers at once. Each dashboard component reads one report.

**Q: What does "running user" mean?**
The user whose permissions decide what data the dashboard shows. Here it's the logged-in user (a dynamic dashboard), so an Approver would see less than an Organizer.

**Q: How do you know a number on the dashboard is correct?**
I ran each report and compared it to the data: for example 15 events, 314 registrations, and per-event counts matched the demo data I loaded.

**Q: What are the open leads for?**
Marketing follow-up. Anyone pending, rejected or turned away stays an open lead; booking or approval closes it.

**Q: Why can a booking count exceed capacity?**
Approved VIPs can go over capacity by design. That's why Fill % can be above 100% (AI Masterclass).

**Q: Is the dashboard live?**
It reads the reports when refreshed, so it reflects new registrations after a refresh.

---

## Questions that span the whole project

### Architecture and design
**Q: Draw the flow of a booking end to end.**
Wizard → `registerCandidate` (lock event, decide, find/create person, Opportunity) → Registration → flows (Seat Engine or VIP chain) → roll-up and emails → reports.

**Q: What are the layers of protection against overbooking?**
(1) live seat count shown in the wizard, (2) row lock and decision in Apex, (3) the validation rule on Registration, (4) the seat counter floored at 0.

**Q: Why mix flows and Apex?**
Flows for what they do well (react to saves, approvals, emails); Apex for locking, lead conversion and multi-step logic; each used where it's the simplest correct tool.

**Q: What would you change for production?**
Move to permission sets, add a sandbox and a deployment pipeline, add CAPTCHA and rate limiting on the public form, harden sharing, add monitoring and error logging, and test with large volumes.

### Testing and quality
**Q: How did you test?**
Apex tests (19 passing) cover the three outcomes, de-duplication, an existing Contact or Lead, already-registered, rejected-can-retry, closed event, validation errors, the validation rule, the seat flow, approval and rejection, and the new lead rules. Test data is created in the tests. Flows run during these tests, so the tests prove the flows too. I also loaded demo data and ran each report.

**Q: What coverage is required?**
75% of Apex lines to deploy to production, and every test must pass. Coverage isn't a goal in itself; the assertions matter.

**Q: What is `Test.startTest()` / `stopTest()`?**
They mark the section under test and give it a fresh set of governor limits; asynchronous work finishes at `stopTest()`.

### Governor limits and scale
**Q: Name key synchronous limits.**
100 SOQL queries, 150 DML statements, 50,000 rows queried, 10,000 DML rows, about 10 seconds of CPU, and 6 MB of heap per transaction.

**Q: Is your code bulk-safe?**
The flows are batched by the platform, so loading many records doesn't multiply the limit usage. The wizard's Apex handles one person per call, so bulk isn't needed there: a submit uses only a handful of queries and DML statements.

### Security
**Q: How does the system keep data safe?**
Profiles and field-level security per role, hidden tabs, record access through sharing, and the guest user restricted to two classes and a few fields. The public Apex is `without sharing` but exposes only safe fields and validates its input.

**Q: What is CRUD and FLS and who enforces them in Apex?**
Create/Read/Update/Delete on objects, and field-level security. Apex in system mode does **not** enforce them automatically; you add `WITH USER_MODE` (or `as user`) when you want it.

### Troubleshooting stories (these show you really did it)
- **Validation rule on the wrong object:** on Event it blocked the flow's own update to 0 seats, so the last seat could not be booked. Fix: move it to Registration and add `ISNEW()`.
- **Invisible fields:** fields deployed from XML had no field-level security, so even admins couldn't see them. Fix: grant access in a profile or permission set.
- **Guest user and API 68:** guests couldn't read records. Fix: pin the Apex to API 62.
- **Duplicate rules from Apex:** an "Allow + Alert" duplicate rule is treated as an error from Apex. Fix: `DuplicateRuleHeader.allowSave`.
- **Toasts on LWR:** not displayed. Fix: show errors inline too.
- **Approvals from a guest:** a guest can't submit them. Fix: Auto Submit as the Event Owner.
- **Empty Leads tab:** the Apex converted every lead at once, so none stayed open. Fix: keep an open lead for anyone without a seat.

### Honest limits (say these before they ask)
- "Their own registrations" for a Normal User can't be enforced with a profile because Registration is Master-Detail and events are public.
- The custom Lead email duplicate rule is inactive; the Apex does the email de-duplication.
- There is an unactivated draft of the reminder flow; version 4 is the one running.
- Four licences limit how many users can exist at once (Demo Attendee is inactive).
- Data in the demo is generated; the public site depends on the Experience site being Live and email on org-wide address verification.
- A person who is both a Contact and an open Lead is intentional (the registration needs the Contact), but it is a duplicate record to manage.

---

## Quick reference: everything and its API name
| Thing | Name |
|---|---|
| Objects | `Event__c`, `Registration__c` |
| Event fields | `Start_Date__c`, `Max_Seats__c`, `Remaining_Seats__c`, `Status__c`, `Allow_Special_Requests__c`, `Total_Registrations__c` |
| Registration fields | `Event__c` (M-D), `Contact__c`, `Opportunity__c`, `Status__c`, `Event_Owner__c` |
| Apex | `EventController`, `RegistrationHandler` (+ tests) |
| LWC | `registrationWizard` |
| Rule | `Registration__c.Block_When_Full` |
| Flows | `Event_Init_Seats`, `sit_engine` (Seat Engine), `Event_Reminder_24h`, `VIP_Prep`, `VIP_Auto_Submit`, `VIP_Outcome` |
| Approval | `Registration__c.VIP_Request` |
| Emails | A (booked), B (reminder), C (approved), D (declined) |
| Profiles | Event Organizer, Event Approver, Normal User (+ guest profile "Event Registration Profile") |
| Roles | Event Organizer → Event Approver → Event Attendee |
| App | Event Registration |
| Site | Event Registration, `/vforcesite` |
| Reports | Events - Total Count, Registrations - Total Count, Registrations per Event, Capacity vs Bookings |
| Dashboard | Event Demand Dashboard |
