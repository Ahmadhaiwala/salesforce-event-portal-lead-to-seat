# Event Registration on Salesforce: project documentation

Org: **event_registration** (Developer Edition, CLI alias `vscodeOrg`)
Source of the design: the *From Clicks to Code* masterclass deck (EvoqTech).
Everything described here exists as files in this folder (`force-app/...`) and is deployed to the org.

---

## 1. What the system does (one paragraph you can say out loud)

A person fills a 3-screen wizard and picks an event. Salesforce **always** records the person
(Lead -> Account -> Contact) and a deal (Opportunity), even when the event is full, because their
interest is valuable. Then one of three things happens:

| Situation | Registration | Opportunity | Seats | Email |
|---|---|---|---|---|
| Seat free | **Confirmed** | **Closed Won** | -1 (flow) | Email A sent (flow) |
| Full, special requests **off** | none (blocked) | **Closed Lost** | unchanged | message "pick another event" |
| Full, special requests **on** | **Pending Approval** | **Prospecting** (open) | unchanged until approved | none yet |

When an owner later flips a Pending registration to **Approved**, a trigger takes the seat and closes the deal.

---

## 2. How the pieces fit

```
 LWC registrationWizard  --(Apex)-->  EventController.registerCandidate
                                              |
              find/create Contact (Lead convert) + always create Opportunity
                                              |
                       insert Registration__c (Confirmed / Pending Approval)
                                              |
        +-------------------------------------+------------------------------+
        |                                                                    |
 Validation rule Block_When_Full                         Flow Seat_Engine (after create, Confirmed)
 (runs BEFORE save: stops a new                          seat -1 -> Opportunity Closed Won -> Email A
  registration on a full event)
                                              
 Later, owner sets Status = Approved
        -> RegistrationTrigger -> RegistrationHandler: seat -1 (never below 0) + Opportunity Closed Won

 Flow Event_Init_Seats (before create on Event): Remaining Seats = Max Seats
```

Order of execution on a Registration insert: validation rule -> record is saved -> Seat_Engine flow.

---

## 3. File map (what to open, in the order you would explain it)

All paths are under `force-app/main/default/`.

| # | File | Type | One-line purpose |
|---|---|---|---|
| 1 | `objects/Event__c/Event__c.object-meta.xml` | Custom object | The event (name, capacity) |
| 2 | `objects/Event__c/fields/*.field-meta.xml` (6) | Fields | Start, Max Seats, Remaining Seats, Special Requests, Status, Total Registrations |
| 3 | `objects/Registration__c/Registration__c.object-meta.xml` | Custom object | One person's registration |
| 4 | `objects/Registration__c/fields/*.field-meta.xml` (6) | Fields | Event (master-detail), Contact, Opportunity, Email, First Name, Status |
| 5 | `objects/Registration__c/validationRules/Block_When_Full.validationRule-meta.xml` | Validation rule | "The bouncer" |
| 6 | `flows/Event_Init_Seats.flow-meta.xml` | Flow (before-save) | Sets Remaining = Max on a new event |
| 7 | `flows/Seat_Engine.flow-meta.xml` | Flow (after-save) | Seat -1, Closed Won, Email A |
| 8 | `classes/EventController.cls` | Apex | Backend of the wizard |
| 9 | `classes/RegistrationHandler.cls` + `triggers/RegistrationTrigger.trigger` | Apex | VIP approval: seat -1 + Closed Won |
| 10 | `classes/*Test.cls` | Apex tests | 14 tests, 97% coverage |
| 11 | `lwc/registrationWizard/*` | LWC | The 3-screen wizard UI |
| 12 | `permissionsets/Event_Registration_Access.permissionset-meta.xml` | Permission set | Who can see the objects and fields |
| 13 | `tabs/*.tab-meta.xml` | Tabs | Menu entries for the two objects |

Every `*.xml` is **metadata**: a text description of something you would otherwise click together in Setup.
Salesforce reads it on deploy and builds the object, field, flow and so on. That is why one XML file
is equal to "a few minutes of clicking".

---

## 4. Data model (files 1 to 4)

### Event__c
| Field | Type | Why |
|---|---|---|
| Name | Text(80) | Event name |
| Start_DateTime__c | Date/Time, **required** | When it starts (also shown in Email A) |
| Max_Seats__c | Number(5,0), **required** | Capacity |
| Remaining_Seats__c | Number(5,0) | Live count. Written by flows/trigger. A normal Number on purpose: a formula or roll-up cannot be written by a flow |
| Allow_Special_Requests__c | Checkbox | The VIP switch: full + ticked means "send to approval" instead of "block" |
| Status__c | Picklist Open/Closed/Cancelled | The wizard only lists **Open** events |
| Total_Registrations__c | **Roll-Up Summary (COUNT)** | The parent counts its children with zero code. Only possible because the link is Master-Detail |

### Registration__c
| Field | Type | Why |
|---|---|---|
| Name | Auto Number `REG-{0000}` | Booking reference shown in the email |
| Event__c | **Master-Detail** -> Event | Required link; makes the roll-up possible; deleting an event deletes its registrations |
| Contact__c | Lookup -> Contact | Who registered |
| Opportunity__c | Lookup -> Opportunity | The deal that records the outcome |
| Email__c | Email, **required** | Where Email A goes. Required so the email action can never get an empty address |
| First_Name__c | Text(80), **required** | Personalises the email |
| Status__c | Picklist | Pending Approval, Confirmed, Approved, Rejected |

**Talking points**
- Lookup vs Master-Detail: lookup = loose, child survives; master-detail = tight, child dies with parent and
  unlocks roll-ups. Registration -> Event is master-detail, so Registration has **no owner and no sharing setting of its own**
  (`sharingModel = ControlledByParent`); it inherits the Event's access.
- Registration is the **junction** between people and events (many people per event, many events per person).

### Two details worth knowing
- **Relationship names.** On Contact and Opportunity the child relationship is called `Event_Registrations`
  (not `Registrations`) because the old deleted Registration object still reserved that name.
- **Required fields and permission sets.** Salesforce always shows required fields, so they must **not** be listed
  in a permission set (deploy fails: "You cannot deploy to a required field"). That is exactly the error we hit.

---

## 5. Validation rule `Block_When_Full` (file 5)

```
ISNEW()
&& Event__r.Remaining_Seats__c <= 0
&& Event__r.Allow_Special_Requests__c = FALSE
```
Error message: "Sorry - this event is full. Please choose another upcoming event!"

- Rule fires when the formula is **TRUE** -> save blocked.
- `Event__r.` is the cross-object reference from Registration to its Event.
- **Two deliberate differences from the deck:**
  1. Lives on **Registration__c** (the deck's lab says Registration; an earlier attempt had put it on Event).
  2. Added **`ISNEW()`**. Without it, once an event becomes full nobody could edit an existing Confirmed
     registration for that event (even a typo fix), because the rule would re-fire on every edit.
- If special requests are on, the rule lets the save through and the approval path takes over.

---

## 6. Flows (files 6 and 7)

### 6a. `Event_Init_Seats` (record-triggered, **before** save, Event, on create)
- Entry condition: `Remaining_Seats__c` **is blank**.
- One Assignment: `$Record.Remaining_Seats__c = $Record.Max_Seats__c`.
- Why: a new event should start with every seat free. Before-save flows change the record being saved with no extra DML, so this is the cheapest kind.
- Added by me; the deck leaves Remaining Seats to be typed by hand.

### 6b. `Seat_Engine` (record-triggered, **after** save, Registration, on create)
This is the flow you asked about. Entry condition: `Status__c = Confirmed`.

| Order | Element | Type | What it does |
|---|---|---|---|
| - | `fNewSeats` | Formula (Number) | `{!$Record.Event__r.Remaining_Seats__c} - 1` |
| 1 | Decrease Seats | Update Records (Event) | Where `Id = {!$Record.Event__c}` set `Remaining_Seats__c = fNewSeats` |
| 2 | Has Opportunity? | Decision | Is `$Record.Opportunity__c` null = false? Yes -> step 3, No -> step 4 |
| 3 | Opportunity Closed Won | Update Records (Opportunity) | Where `Id = {!$Record.Opportunity__c}` set `StageName = Closed Won` |
| 4 | Send Email A | Action: Send Email | To `{!$Record.Email__c}`, subject `ttSubjectA`, body `ttEmailA` |

- **Why after-save:** it changes *other* records (Event, Opportunity) and sends an email; that needs the record to exist already.
- **Why the Decision:** a Registration without an Opportunity must not crash the flow.
- **Email A** is built inside the flow with two Text Templates (`ttSubjectA`, `ttEmailA`) that use merge fields
  (`{!$Record.First_Name__c}`, `{!$Record.Event__r.Name}`, `{!$Record.Name}`...). No separate Email Template/Alert is needed.
- Simplifications to mention honestly: the email is plain text with no emoji; the date prints in the org's default format (UTC).

**Known risk:** if the email cannot be sent (for example Setup > Deliverability is set to *System email only*),
the flow errors and Salesforce rolls the **whole registration back**. The default for a Developer org is *All email*.

---

## 7. Apex (files 8 to 10)

### 7a. `EventController` (the wizard's backend)
- `with sharing`: respects the user's record access.
- **`getOpenEvents()`** `@AuraEnabled(cacheable=true)`: Open events starting within the next 4 months, soonest first, `WITH USER_MODE` (enforces field-level security). Cacheable so the LWC can `@wire` it.
- **`registerCandidate(Map<String,Object> data)`** runs on Submit:
  1. Validates required values (first/last name, email, event).
  2. Reads the Event **`FOR UPDATE`** = locks the row so two people cannot take the last seat at the same millisecond.
  3. `findOrCreateContact`: reuse a Contact with the same email; else reuse/create a Lead and **convert** it (`Database.LeadConvert`, `setDoNotCreateOpportunity(true)` because we make our own Opportunity). This is the code version of de-duplication.
  4. **Always** inserts an Opportunity (+ an `OpportunityContactRole`): `Closed Won` / `Prospecting` / `Closed Lost` depending on the three scenarios.
  5. Inserts the Registration (Confirmed or Pending Approval), **except** full + no special request, where it deliberately inserts none (the validation rule would reject it) and returns `FULL`.
  6. Returns a `RegistrationResult` (`outcome` BOOKED / PENDING / FULL, `message`, `registrationId`).
- It does **not** change seat counts itself; the flow (Confirmed) or the trigger (Approved) does.
- Any `AuraHandledException` uses `setMessage` so the LWC shows our text instead of "Script-thrown exception".

### 7b. `RegistrationTrigger` + `RegistrationHandler`
- Trigger is **after update only**, no logic, just calls the handler (best practice: one trigger per object, logic in a class).
- Handler: when `Status__c` changes to **Approved**:
  - counts approvals per event in a `Map<Id, Integer>`,
  - **one** SOQL `FOR UPDATE` on the Events, subtracts the seats, floors at 0 (a VIP may exceed capacity, the counter never goes negative), **one** `update`,
  - **one** SOQL + **one** `update` to set the Opportunities to Closed Won.
- **Bulk safe** = no SOQL/DML inside loops, so 200 records cost the same number of queries as 1.
- Recursion guard is a `Set<Id>` (not a Boolean) so bulk loads over 200 records, which run the trigger several times in one transaction, are still handled.

### 7c. Why no trigger on insert (deviation from the deck)
The deck's trigger also decrements seats on insert. The Day-1 flow already does that. Doing both would take **two** seats per booking.
So: flow = Confirmed on create; trigger = Approved on update. If you prefer the code route, deactivate `Seat_Engine` and add the insert logic to the handler.

### 7d. Tests (`EventControllerTest`, `RegistrationHandlerTest`)
Result of the last run: **14 / 14 passed, org-wide coverage 97%** (`RegistrationHandler` 100%, `RegistrationTrigger` 100%, `EventController` 97%).

| Test | Proves |
|---|---|
| normalBookingConfirmsAndTakesSeat | Scenario 1: Confirmed, Closed Won, seats 5 -> 4 |
| fullEventWithoutSpecialRequestIsRejectedButInterestKept | Scenario 2: no Registration, Closed Lost, Contact still created |
| fullEventWithSpecialRequestGoesPending | Scenario 3: Pending Approval, Prospecting, no seat taken |
| returningPersonReusesTheSameContact | De-duplication |
| missingRequiredFieldsAreRejected | Input validation |
| openEventsListContainsFutureOpenEvents | Closed events are hidden |
| newEventStartsWithAllSeatsFree | `Event_Init_Seats` flow |
| confirmedRegistrationRunsSeatEngineFlow | `Seat_Engine` flow end to end |
| pendingRegistrationDoesNotTakeSeat | Flow ignores non-Confirmed |
| validationRuleBlocksFullEvent | `Block_When_Full` |
| approvalTakesSeatAndClosesOpportunity | Trigger happy path |
| approvalNeverMakesSeatsNegative | Floor at 0 |
| rejectionDoesNotTouchSeats | Other status changes are ignored |
| bulkApprovalOf200IsBulkSafe | 200 records in one go |

Best practices used: `@isTest`, own test data, `Test.startTest()/stopTest()`, `Assert.areEqual`, happy path + failure + bulk.

---

## 8. LWC `registrationWizard` (file 11)

Four files = one component:
- **`.html`**: the structure. `lwc:if / lwc:else` show one screen at a time (Personal, Professional, Pick Event) with a progress indicator.
- **`.js`**: the logic. Key ideas:
  - `@wire(getOpenEvents)` fetches events automatically and re-renders when data arrives.
  - `form` holds everything typed; `handleChange` updates it from each input's `name`.
  - `eventCards` (a getter) turns each Event into a card: seats-left badge, and **greyed out + disabled when full unless special requests are allowed**.
  - `screenIsValid()` uses `reportValidity()/checkValidity()` so required fields block **Next**.
  - `handleSubmit` calls Apex `registerCandidate`, then `refreshApex` (seat counts changed). Outcome `FULL` -> toast + back to screen 3; `BOOKED`/`PENDING` -> success screen.
- **`.css`**: card look (selected, disabled, badge colours).
- **`.js-meta.xml`**: where it may be used: App page, Home page, Experience Cloud page.

---

## 9. Permission set `Event_Registration_Access` (file 12)

**Why it exists:** fields deployed from metadata are **not automatically visible** to any profile, which is the cause of the
earlier flow error *"The Remaining_Seats__c field doesn't exist on Event__c, or you don't have access"*. The field was there; nobody could see it.

Contains: read/create/edit/delete on both objects, field access (read/edit; roll-up read-only), tab visibility, access to the two Apex classes.
It is already **assigned to your user**. Assign it to anyone else who needs the data.

---

## 10. Changes made to your org, in order (audit trail)

1. Read the org with the Salesforce CLI (describe objects, list flows, list users). **No changes.**
2. Created permission set `Event_Registration_Access` (first version) and assigned it. It briefly blocked itself on required fields.
3. On your instruction ("delete both objects"), after confirming both had **0 records**:
   unassigned and deleted that permission set; deleted the roll-up field `Event__c.Total_Registrations__c`; deleted `Registration__c`; deleted `Event__c`
   (this also removed the old `Block_When_Full` rule that had been on Event).
4. Deployed this project (26 components): 2 objects, 12 fields, 1 validation rule, 2 tabs, 2 flows, 4 classes, 1 trigger, 1 LWC, 1 permission set.
5. Assigned the new permission set to your user and ran the Apex tests (14/14 passed). The test data rolled back; the org has **0** Events and **0** Registrations.

The deleted objects stay in **Setup > Object Manager > Deleted Objects** for 15 days; the new ones reuse the same API names and deployed without needing them erased.

---

## 11. Differences from the deck (be upfront about these)

| Deck | This project | Reason |
|---|---|---|
| Validation rule on Registration, no `ISNEW()` | On Registration **with `ISNEW()`** | Don't block edits of existing registrations |
| "Registration OWD = Private" | `ControlledByParent` | A master-detail child cannot have its own OWD |
| Trigger decrements seats on insert | Flow does it; trigger handles **Approved** only | Avoid double-counting |
| Remaining Seats typed by hand | `Event_Init_Seats` flow sets it | Fewer manual errors |
| Event OWD (not specified) | Public Read/Write | Simplest for the demo; tighten for production |
| Approval submit in Apex | **Not submitted** (no approval process yet) | Approval Process is not built |

---

## 12. Not built yet (the rest of the Day-1 lab)

Duplicate/Matching rules on Lead, the **Approval Process** (VIP waitlist) and Emails **B/C/D**, the 24-hour **reminder** scheduled flow,
reports and the **demand dashboard**, page layouts, and the **Experience Cloud** public site (the Guest user would also need
access to the objects and the Apex class). The wizard works inside the Lightning app and is ready to be placed on a community page.

---

## 13. How to deploy, test and re-use this folder

Prerequisites: Salesforce CLI (`sf`) authorised to the org (already: alias `vscodeOrg`).

```powershell
cd seat-engine
sf project deploy start --source-dir force-app -o vscodeOrg --dry-run --test-level NoTestRun   # check only
sf project deploy start --source-dir force-app -o vscodeOrg --test-level NoTestRun             # real deploy
sf org assign permset -n Event_Registration_Access -o vscodeOrg                                  # once per user
sf apex run test --class-names EventControllerTest --class-names RegistrationHandlerTest --code-coverage --result-format human --wait 10 -o vscodeOrg
```

To see it in the UI: App Launcher > **Events** / **Registrations**. Add the **Registration Wizard** component to a Lightning page in
Lightning App Builder (Setup > Lightning App Builder).

### Manual smoke test (2 minutes)
1. Create an **Event** (Max Seats = 2, Status = Open, a start date in the next 4 months). Confirm **Remaining Seats = 2** (set by `Event_Init_Seats`).
2. Create a **Registration** with Status = Confirmed (with Email and First Name). Confirm Remaining Seats = **1** and the email arrives.
3. Set the Event's Remaining Seats to 0 and try a new Registration: you get the **"this event is full"** error.
4. Tick **Allow Special Requests** on the event and register again: it saves. Set that registration to **Approved**: the Opportunity becomes Closed Won and seats stay at 0.

---

## 14. Quick Q&A for explaining it

- **Why a flow *and* Apex?** Flows cover the simple, no-code path (Day 1). Apex is needed where a flow can't: row locking (`FOR UPDATE`), converting leads, one-call-many-records logic, and the wizard's backend.
- **Why is Remaining Seats a Number and not a formula?** A flow/trigger must be able to write it. Capacity minus a roll-up would be read-only.
- **Why Master-Detail?** Roll-up summary (Total Registrations) needs it, and registrations should not outlive their event.
- **Why does a full event still create a Lead and Opportunity?** The unmet demand is a sales/marketing signal (the dashboard idea in the deck).
- **What stops two people booking the last seat?** `FOR UPDATE` on the Event row inside `registerCandidate`, plus the validation rule as a second line of defence.
- **What does "bulk safe" mean?** The code does the same few queries/updates for 1 record or 200.
