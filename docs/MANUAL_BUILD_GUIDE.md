# Manual build guide: how to create everything by hand, step by step

Use this to explain the project as if you built it yourself in Setup. Every step says **where to click**,
**what to type**, and **why**. The order matters: each step needs the one before it.

Where the code files (`force-app/...`) are mentioned, they are the same thing written as text.
Building by hand and deploying the files give the same result.

```
Order of work
 1. Event object + its fields          (the "parent")
 2. Registration object + its fields   (the "child", linked to Event)
 3. Roll-up on Event                   (needs the child to exist)
 4. Validation rule                    (needs fields on both objects)
 5. Flow 1: Event Init Seats
 6. Flow 2: Seat Engine (+ Email A)    (needs everything above)
 7. Email deliverability check
 8. Apex: classes, trigger, tests      (Developer Console)
 9. LWC wizard                         (VS Code)
10. Test the whole thing
```

---

## Before you start
- A Salesforce **Developer Edition** org and a user with the **System Administrator** profile.
- Open **Setup** (gear icon, top right -> **Setup**).
- Use **Lightning Experience**. Every path below starts from Setup.

**One rule to remember for every field you create:** the wizard has a screen
**"Establish field-level security"**. Tick **Visible** for **System Administrator** (and any other profile that needs it).
If you skip it, the field exists but nobody can see it, and a flow then fails with
*"The field doesn't exist on the object, or you don't have access to the field."*
That is exactly the error you hit earlier. (Required fields are always visible, so that screen is greyed out for them.)

---

## STEP 1. Create the Event object

**Click:** Setup -> **Object Manager** (top tab) -> **Create** (top right) -> **Custom Object**

| Field on screen | What you type / choose | Why |
|---|---|---|
| Label | `Event` | Name users see |
| Plural Label | `Events` | Used in lists and tabs |
| Starts with vowel sound | tick it | "an Event" instead of "a Event" |
| Object Name | `Event` (auto-filled) | The **API name** becomes `Event__c`; the `__c` marks a custom object |
| Description | An event people can register for | Documents it for admins |
| Record Name Label | `Event Name` | Label of the main name field |
| Data Type | **Text** | Event names are words, e.g. "AI Bootcamp" |
| Allow Reports | tick | Needed for the dashboard later |
| Allow Activities | tick | Lets you log tasks/events on it |
| Allow Search | tick | So it shows up in global search |
| Deployment Status | **Deployed** | "In Development" would hide it from users |
| Launch New Custom Tab Wizard | tick | Creates a menu tab for it |

Click **Save**. In the Tab wizard choose a **Tab Style** (any icon, e.g. Calendar), click **Next** -> **Next** -> **Save**.

**Say:** "An object is a table. Salesforce built the table, the screens, the search, the reports and the security hooks for me."

**Sharing (OWD):** Setup -> **Sharing Settings** -> Organization-Wide Defaults -> **Edit** -> Event = **Public Read/Write** (the default). It is the baseline for who can see events.

---

## STEP 2. Create the 5 fields on Event

**Click:** Object Manager -> **Event** -> **Fields & Relationships** -> **New**

Each field uses the same 4-screen wizard:
1. choose the data type -> **Next**
2. fill in the details -> **Next**
3. **field-level security**: tick Visible for System Administrator -> **Next**
4. page layouts: leave "Event Layout" ticked -> **Save** (or **Save & New** to go to the next field)

### 2a. Start DateTime
- Data type: **Date/Time**
- Field Label: `Start DateTime` (API name auto-fills to `Start_DateTime__c`)
- Description: `When the event starts`
- tick **Required**
- Why: the email shows the date, and the wizard only lists events that start in the next 4 months.

### 2b. Max Seats
- Data type: **Number**
- Label: `Max Seats`, Length: `5`, Decimal Places: `0`
- tick **Required**
- Why: total capacity (e.g. 60). Length 5 means up to 99999.

### 2c. Remaining Seats
- Data type: **Number**, Label: `Remaining Seats`, Length `5`, Decimal Places `0`
- Not required
- Description: `Decremented by flow/trigger; Validation Rule checks it`
- **Why a plain Number and not a Formula?** A flow or trigger can only write to a plain Number. A formula or roll-up is read-only, so the flow could never subtract a seat from it.

### 2d. Allow Special Requests
- Data type: **Checkbox**, Label: `Allow Special Requests`, Default: **Unchecked**
- Why: this one switch drives the VIP path. Full + unchecked means "block". Full + checked means "send to approval".

### 2e. Status
- Data type: **Picklist**, Label: `Status`
- Choose "Enter values, with each value separated by a new line" and type:
  ```
  Open
  Closed
  Cancelled
  ```
- Tick **Restrict picklist to the values defined in the value set** (stops bad values from imports).
- After saving, open the field and set **Open** as the default value.
- Why: the wizard only shows events whose Status is Open.

> **Total Registrations** is added later, in Step 4, because it needs the Registration object to exist first.

---

## STEP 3. Create the Registration object

**Click:** Object Manager -> **Create** -> **Custom Object**

| Field on screen | What you type / choose |
|---|---|
| Label | `Registration` |
| Plural Label | `Registrations` |
| Object Name | `Registration` (API name `Registration__c`) |
| Description | One person's registration for one event |
| Record Name Label | `Registration Ref` |
| Data Type | **Auto Number** |
| Display Format | `REG-{0000}` |
| Starting Number | `1` |
| Allow Reports / Search | tick |
| Deployment Status | **Deployed** |
| Launch New Custom Tab Wizard | tick (pick the Ticket icon) |

Why **Auto Number**: you never type a name for a registration. Salesforce numbers them REG-0001, REG-0002... That number is the **booking reference** in the email.

---

## STEP 4. Create the 6 fields on Registration

**Click:** Object Manager -> **Registration** -> **Fields & Relationships** -> **New**

**Create the Master-Detail field FIRST.** Salesforce only lets you add a master-detail relationship while the child object is still empty and has no other required lookups, so doing it first avoids problems.

### 4a. Event (Master-Detail)
- Data type: **Master-Detail Relationship** -> **Next**
- Related To: **Event** -> **Next**
- Field Label: `Event` (API name `Event__c`)
- Sharing Setting: **Read/Write**
- Leave **Allow reparenting** unticked
- Related list label: `Registrations`
- Save through the remaining screens.
- **Why Master-Detail and not Lookup?**
  1. It makes the Event the *boss* of the registration: delete an event and its registrations go too.
  2. It is the **only** relationship type that allows a **Roll-Up Summary** (Step 5).
  3. The Registration has no owner and no sharing setting of its own; it uses the Event's access.
- **Say:** "Lookup is a loose link. Master-Detail is a tight bond. The Registration cannot exist without its Event."

### 4b. Contact (Lookup)
- Data type: **Lookup Relationship** -> Related To: **Contact**
- Label: `Contact`
- What to do if the Contact is deleted: **Clear the value of this field** (a registration should survive)
- Related list label: `Event Registrations`
- Why: who registered.

### 4c. Opportunity (Lookup)
- Data type: **Lookup Relationship** -> Related To: **Opportunity**
- Label: `Opportunity`, same delete option, related list label `Event Registrations`
- Why: the deal that records the outcome (Closed Won, Open or Closed Lost).

### 4d. Email
- Data type: **Email**, Label: `Email`, tick **Required**
- Why: Email A is sent to this address. Required means the email step can never receive an empty address.

### 4e. First Name
- Data type: **Text**, Label: `First Name`, Length `80`, tick **Required**
- Why: personalises the email ("Hi Aisha").

### 4f. Status
- Data type: **Picklist**, Label: `Status`, values (one per line):
  ```
  Pending Approval
  Confirmed
  Approved
  Rejected
  ```
- Tick **Restrict picklist...**
- Why: it is the registration's life cycle. The flow reacts to **Confirmed**; the trigger reacts to **Approved**.

---

## STEP 5. Roll-up on Event: Total Registrations

**Click:** Object Manager -> **Event** -> **Fields & Relationships** -> **New** -> **Roll-Up Summary** -> **Next**
(this option only appears now because Registration is a master-detail child of Event)

- Label: `Total Registrations`
- Summarized Object: **Registration**
- Roll-Up Type: **COUNT**
- Filter Criteria: **All records should be included in the calculation**
- Field-level security: Visible for System Administrator
- **Say:** "The parent counts its children by itself. No code, always up to date."

---

## STEP 6. Validation rule: Block_When_Full (the "bouncer")

**Click:** Object Manager -> **Registration** -> **Validation Rules** -> **New**

| Field | Value |
|---|---|
| Rule Name | `Block_When_Full` |
| Active | tick |
| Description | Blocks a NEW registration when the event is full and special requests are not allowed. |
| Error Condition Formula | see below |
| Error Message | `Sorry - this event is full. Please choose another upcoming event!` |
| Error Location | **Top of Page** |

Formula (build it with **Insert Field**, which avoids typos):
```
ISNEW()
&& Event__r.Remaining_Seats__c <= 0
&& Event__r.Allow_Special_Requests__c = FALSE
```
Click **Check Syntax** -> **Save**.

**How to explain each line:**
- A validation rule blocks the save when the formula is **TRUE**.
- `ISNEW()` is TRUE only while a *new* record is being created. Without it, once an event is full nobody could even edit an existing registration on it.
- `Event__r.Remaining_Seats__c` follows the Event link up to the parent and reads its seat count. `__r` is the relationship; `__c` is the field.
- `<= 0` means no seats left.
- `Event__r.Allow_Special_Requests__c = FALSE` means this event does not accept VIP requests.
- `&&` is AND: **all three** must be true to block.

---

## STEP 7. Flow 1: Event Init Seats (before-save)

**Why:** when you create an Event, Remaining Seats should start equal to Max Seats, without anyone typing it.

**Click:** Setup -> Quick Find "Flows" -> **Flows** -> **New Flow** -> **Record-Triggered Flow** -> **Create**

**Configure Start:**
| Setting | Value |
|---|---|
| Object | **Event** |
| Trigger the flow when | **A record is created** |
| Condition Requirements | **All Conditions Are Met (AND)** |
| Field / Operator / Value | `Remaining Seats` / **Is Null** / **True** |
| Optimize the flow for | **Fast Field Updates** (this is the "before-save" mode) |

**Add Element -> Assignment:**
- Label: `Set Remaining Seats`
- Variable: `{!$Record} > Remaining Seats` | Operator: **Equals** | Value: `{!$Record} > Max Seats`

**Save:** Flow Label `Event Init Seats`, API name `Event_Init_Seats` -> **Save** -> **Activate**.

**How to explain it:** "Before-save" means the flow edits the record while it is being saved, so no second save is needed. It is the cheapest, fastest kind of flow. It only fills the field when it is empty, so a typed value is never overwritten.

---

## STEP 8. Flow 2: Seat Engine (the one you asked about)

**Click:** Flows -> **New Flow** -> **Record-Triggered Flow** -> **Create**

### 8.1 Start element
| Setting | Value |
|---|---|
| Object | **Registration** |
| Trigger the flow when | **A record is created** |
| Condition Requirements | **All Conditions Are Met (AND)** |
| Field / Operator / Value | `Status` / **Equals** / `Confirmed` |
| Optimize the flow for | **Actions and Related Records** (this is "after-save") |

**Why after-save?** This flow changes *other* records (Event, Opportunity) and sends an email. Those actions need the registration to exist already, which is only true after it is saved.
**Why the condition?** So the flow runs only for confirmed registrations. Pending or rejected ones must not take a seat.

### 8.2 New Resource: Formula `fNewSeats`
**Click:** **New Resource** (left panel)
- Resource Type: **Formula**
- API Name: `fNewSeats`
- Data Type: **Number**, Decimal Places: `0`
- Formula: `{!$Record.Event__r.Remaining_Seats__c} - 1`
  (use **Insert a resource** -> Triggering Registration -> Event > -> Remaining Seats, then type ` - 1`)
- **Check Syntax** -> **Done**

**Say:** "It reads the Event's current seats through the Master-Detail link and subtracts the seat this booking takes."

### 8.3 Update Records: "Decrease Seats"
Click **+** under Start -> **Update Records**
- Label: `Decrease Seats`
- How to find records: **Specify conditions to identify records, and set fields individually**
- Object: **Event**
- Condition: `Id` **Equals** `{!$Record.Event__c}`  (Triggering Registration -> **Event ID**, the plain field, not the one with ">")
- Set Field Values: `Remaining_Seats__c` = `{!fNewSeats}`

### 8.4 Decision: "Has Opportunity?"
Click **+** -> **Decision**
- Label: `Has Opportunity?`
- Outcome 1 label: `Has Opp` | Condition: `{!$Record.Opportunity__c}` **Is Null** **False**
- Default outcome label: `No Opp`

**Why:** if a registration has no Opportunity, trying to update one would make the flow fail.

### 8.5 Update Records: "Opportunity Closed Won" (on the Has Opp path)
- Object: **Opportunity**
- Condition: `Id` **Equals** `{!$Record.Opportunity__c}`
- Set Field Values: `StageName` = `Closed Won`

### 8.6 Email A: two Text Templates, then the Send Email action
**New Resource** -> **Text Template** (do this twice):

1. API Name `ttSubjectA`, text: `You are confirmed for {!$Record.Event__r.Name}`
2. API Name `ttEmailA`, switch to **View as Plain Text**, text:
   ```
   Hi {!$Record.First_Name__c},

   Great news - your seat for {!$Record.Event__r.Name} is officially confirmed!

   Date: {!$Record.Event__r.Start_DateTime__c}
   Booking ref: {!$Record.Name}

   Show this email at the entrance for a smooth check-in. See you there!

   Warm regards,
   The Events Team - EvoqTech
   ```
   Insert each `{!...}` with **Insert a resource** so the names are exact.

Then click **+** on the line *below* the Decision where both paths join -> **Action** -> search **Send Email** (Core actions):
- Label: `Send Email A`
- Body: `{!ttEmailA}`
- Subject: `{!ttSubjectA}`
- Recipient Address List: `{!$Record.Email__c}`
- Rich-Text-Formatted Body: leave off

Putting it after the Decision means it runs whichever way the Decision went.

### 8.7 Final layout
```
Start (Registration created, Status = Confirmed)
  -> Decrease Seats
  -> Has Opportunity?
       |- Has Opp -> Opportunity Closed Won -|
       '- No Opp  ---------------------------+-> Send Email A -> End
```

### 8.8 Save and activate
**Save** -> Label `Seat Engine`, API name `Seat_Engine` -> **Debug** (optional) -> **Activate**.

**Why a flow and not code?** "Clicks before code." A flow handles this simple rule without a developer.

---

## STEP 9. Allow Salesforce to send the email

**Click:** Setup -> Quick Find "Deliverability" -> **Deliverability** -> Access Level: **All email** -> **Save**

If this is set to *System email only*, Email A fails and, because the flow errors, **the whole registration is rolled back**.

---

## STEP 10. Apex (Developer Console)

**Open:** gear icon -> **Developer Console**. Create things in this order, because each one uses the one before:

1. **File -> New -> Apex Class** -> name `EventController` -> paste the code from `classes/EventController.cls` -> **Ctrl+S**
2. **File -> New -> Apex Class** -> `RegistrationHandler` -> paste `classes/RegistrationHandler.cls` -> **Ctrl+S**
3. **File -> New -> Apex Trigger** -> Name `RegistrationTrigger`, sObject `Registration__c` -> paste `triggers/RegistrationTrigger.trigger` -> **Ctrl+S**
4. **File -> New -> Apex Class** -> `EventControllerTest` and `RegistrationHandlerTest` -> paste the two test files -> save
5. **Test -> New Run** -> tick both test classes -> **Run**. All 14 should pass. Open **Test -> Overall Code Coverage** to see the percentage.

A save with red errors means a field name is wrong or a field is not visible (see the field-level security rule at the top).

### How to explain what each Apex piece does
- **EventController.getOpenEvents()** returns the open events for the next 4 months. `cacheable=true` lets the LWC `@wire` it.
- **EventController.registerCandidate()** runs on Submit:
  1. checks the required values;
  2. **locks the Event row** (`FOR UPDATE`) so two people cannot take the last seat together;
  3. finds a Contact with the same email, or creates a Lead and converts it (**de-duplication**);
  4. **always** creates an Opportunity: Closed Won / Prospecting / Closed Lost;
  5. creates the Registration (Confirmed or Pending Approval), but **not** when the event is full without special requests;
  6. returns BOOKED, PENDING or FULL to the screen.
- **RegistrationTrigger + RegistrationHandler**: when a Registration changes to **Approved**, take one seat (never below 0) and set the Opportunity to Closed Won. The trigger only calls the handler; the logic is in the class.
- **Bulk safe** = the same number of queries for 1 record or 200 (no queries or updates inside loops).

---

## STEP 11. LWC wizard (VS Code, because the Developer Console cannot build LWC)

1. Install **VS Code** and the extension **Salesforce Extension Pack**.
2. **Ctrl+Shift+P** -> `SFDX: Create Project` -> *Standard* -> name `event-registration` -> choose a folder.
3. **Ctrl+Shift+P** -> `SFDX: Authorize an Org` -> *Project Default* -> log in as your org user.
4. Right-click the `lwc` folder (inside `force-app/main/default`) -> **SFDX: Create Lightning Web Component** -> name `registrationWizard`.
5. Replace the generated `.html`, `.js` and `.js-meta.xml` with ours and add a `registrationWizard.css` file.
6. Right-click the `registrationWizard` folder -> **SFDX: Deploy Source to Org**.
7. In Salesforce: Setup -> **Lightning App Builder** -> **New** -> **App Page** -> drag **Registration Wizard** from the left list onto the page -> **Save** -> **Activate**.

### How to explain the four LWC files
- `.html` is what the user sees. One screen at a time, with a progress bar.
- `.js` is the behaviour. `@wire` loads events automatically. `form` stores what is typed. `eventCards` greys out full events (unless special requests are allowed). `handleSubmit` calls Apex.
- `.css` styles the event cards.
- `.js-meta.xml` says where the component may be placed (App page, Home page, Experience Cloud page).

---

## STEP 12. Test it end to end (what to demonstrate)

1. **Events tab -> New**: name `AI Bootcamp`, Max Seats `2`, a start date within 4 months, Status `Open`.
   Open it and check **Remaining Seats = 2**. (Flow 1 filled it in.)
2. **Registrations tab -> New**: Event = AI Bootcamp, First Name, Email (use your own), Status **Confirmed** -> Save.
   Check the Event: **Remaining Seats = 1**, **Total Registrations = 1**. You should also receive Email A.
3. Edit the Event: set **Remaining Seats = 0**. Try a new Registration (Confirmed). You get the red error **"Sorry - this event is full..."**. That is the validation rule.
4. Edit the Event: tick **Allow Special Requests**. Create a Registration with Status **Pending Approval**. It saves, and no seat is taken.
5. Open that registration and change Status to **Approved**. The Opportunity (if linked) becomes Closed Won; seats stay at 0 because the Apex never goes below zero.
6. Open the **Registration Wizard** page and register through the 3 screens. A new Contact, an Opportunity and a Registration appear. Register again with the same email: no second Contact.

---

## What goes wrong most often (and the fix)

| Symptom | Cause | Fix |
|---|---|---|
| "The field doesn't exist on the object, or you don't have access" | Field-level security not ticked | Field -> **Set Field-Level Security** -> Visible for System Administrator |
| Cannot add a Master-Detail field | Registration already has records, or the field was created after other required lookups | Create the Master-Detail field first, or delete the test data |
| Roll-Up Summary option missing | Registration is not yet Master-Detail to Event | Do Step 4a first |
| Flow saves but nothing changes | Flow is not **Activated** | Open the flow -> **Activate** |
| Registration save fails when Status = Confirmed | Email cannot be sent | Step 9: set Deliverability to **All email** |
| Seats drop by 2 per booking | Both the flow and a trigger decrement on insert | Keep the flow for Confirmed and the trigger for Approved only |
| Cannot delete an object | Another object or field depends on it | Delete in reverse order: roll-up field, then Registration, then Event |

---

## The full field list (cheat sheet)

**Event__c**
| Label | API name | Type | Required |
|---|---|---|---|
| Event Name | Name | Text(80) | yes (standard) |
| Start DateTime | Start_DateTime__c | Date/Time | yes |
| Max Seats | Max_Seats__c | Number(5,0) | yes |
| Remaining Seats | Remaining_Seats__c | Number(5,0) | no |
| Allow Special Requests | Allow_Special_Requests__c | Checkbox | no |
| Status | Status__c | Picklist (Open, Closed, Cancelled) | no |
| Total Registrations | Total_Registrations__c | Roll-Up Summary (COUNT) | n/a |

**Registration__c**
| Label | API name | Type | Required |
|---|---|---|---|
| Registration Ref | Name | Auto Number `REG-{0000}` | standard |
| Event | Event__c | Master-Detail -> Event | yes |
| Contact | Contact__c | Lookup -> Contact | no |
| Opportunity | Opportunity__c | Lookup -> Opportunity | no |
| Email | Email__c | Email | yes |
| First Name | First_Name__c | Text(80) | yes |
| Status | Status__c | Picklist (Pending Approval, Confirmed, Approved, Rejected) | no |

> **Note on the permission set:** building by hand does not need `Event_Registration_Access`. The "Establish field-level security" screen of the field wizard
> does the same job. The permission set exists because when you **deploy from files**, no such screen appears, so the access has to be granted another way.
