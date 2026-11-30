# Demo guide: where to open everything and how to show it

Org: **event_registration** (log in as `<your-login>`).
Setup pages live on `https://<your-org-domain>`
and the normal app on `https://<your-org-domain>`.

---

## 1. Open the app and the wizard

1. Click the **App Launcher** (9 dots, top left).
2. Type **Event Registration** and click it. (A Lightning app made for this project, deployed with the code.)
3. The top menu now shows **Events**, **Registrations** and **Registration Wizard**.
4. Click **Registration Wizard**. This is the 3-screen LWC.

Direct link (opens in whatever app you used last, so the App Launcher route is safer):
`https://<your-org-domain>/lightning/n/Registration_Wizard`

**If the app is missing from the launcher:** your user needs the permission set. Setup -> **Permission Sets** -> `Event Registration Access` -> **Manage Assignments**. It is already assigned to you.

**If the wizard shows "No open events in the next 4 months":** create an Event first (step 3 below). The wizard only lists events with Status = Open that start in the next 4 months.

---

## 2. Open the flows

**Path:** Setup -> Quick Find **Flows** -> **Flows**
Direct: `https://<your-org-domain>/lightning/setup/Flows/home`

In the list, search `Seat` and `Event Init`:

| Flow | Click it to see |
|---|---|
| **Seat Engine** | The seat -1 / Closed Won / Email A flow |
| **Event Init Seats** | The before-save flow that copies Max Seats into Remaining Seats |

- Click the flow name -> it opens in **Flow Builder** (read-only view if it is Active). Click **Edit** to see it on the canvas.
- Use the **Zoom to fit** / **Toggle Canvas Mode** buttons if it opens small.
- Careful when showing: with an Active flow, editing creates a **new version**; it does not change the live one until you click **Activate**.
- **Run history:** in the Flows list, click the dropdown arrow at the end of the row -> **View Details and Versions**.

### Other things to open during the demo
| What | Path |
|---|---|
| Validation rule | Setup -> **Object Manager** -> **Registration** -> **Validation Rules** -> `Block_When_Full` |
| Fields | Object Manager -> **Event** (or **Registration**) -> **Fields & Relationships** |
| Apex classes | Setup -> Quick Find **Apex Classes**, or gear icon -> **Developer Console** -> **File -> Open** |
| Apex trigger | Setup -> Quick Find **Apex Triggers** -> `RegistrationTrigger` |
| LWC code | Only in VS Code (`force-app/main/default/lwc/registrationWizard`) |
| Test results | Developer Console -> **Test -> New Run**, or Setup -> **Apex Test Execution** |
| Email check | Setup -> **Deliverability** -> Access Level must be **All email** |

---

## 3. Demo script (about 5 minutes)

**A. Create the data (30 sec)** - App **Event Registration** -> **Events** -> **New**
- Event Name `AI Bootcamp`, Start DateTime = a date in the next few weeks, Max Seats `2`, Status `Open`, tick **Allow Special Requests** only for the VIP part later.
- Save. **Say:** "I did not type Remaining Seats. The Event Init Seats flow filled in 2."

**B. Book a seat through the wizard (1 min)**
- **Registration Wizard** -> fill screen 1 (use your own email) -> **Next** -> screen 2 -> **Next** -> pick *AI Bootcamp* (card shows "2 seats left") -> **Submit**.
- Toast: "You're booked!". Open the Event: **Remaining Seats = 1**, **Total Registrations = 1**.
- Open the **Registration**: Status **Confirmed**. Open its **Opportunity**: Stage **Closed Won**. Check your inbox for **Email A**.
- **Say:** "Apex created the Lead, Account, Contact and Opportunity. The flow then took the seat and sent the email."

**C. Same person again (30 sec)** - Register again with the same email on another event. Show that there is still **one Contact**.

**D. Fill the event (1 min)** - Register a second person (seats -> 0). The card now says **Full** and is greyed out. Try a third booking from the record page: the red error **"Sorry - this event is full"** appears (the validation rule).

**E. VIP path (1 min)** - Edit the Event, tick **Allow Special Requests**. The card now says **Full - request a spot** and can be picked.
Submit: message "we will check your special request". The Registration is **Pending Approval**, the Opportunity is **Prospecting**.
Change its Status to **Approved**: the Opportunity becomes **Closed Won**, seats stay at 0 (the trigger never goes below 0).

**F. Show the code (1 min)** - Flow Builder (Seat Engine), the validation rule, `EventController` and the trigger. Developer Console -> **Test -> New Run** shows **14 / 14 passed**.

---

## 4. Things to say if asked

- "Why is the flow after-save?" It changes other records and sends an email, so the registration must exist first.
- "What stops two people taking the last seat?" `FOR UPDATE` row lock in Apex, plus the validation rule as a backup.
- "Why also Apex?" Locking, lead conversion and the wizard backend cannot be done in a flow.
- "Is anything not built?" Approval Process, Emails B/C/D, reminder flow, reports/dashboard and the public Experience Cloud site.

---

## 5. Demo data in the "Company" org (loaded 2026-11-26)

Org: `<your-org>` (user `<your-org-alias>`). This is the org with your own build
(`Start_Date__c`, flows `sit_engine`, `VIP_Auto_Submit`, `VIP_Outcome`, `VIP_Prep`).
**Careful:** the CLI alias `vscodeOrg` now points to this org, not to `event_registration`. Always pass the username with `-o`.

Added (your own 7 events and 10 registrations were not touched):
- 6 accounts, 120 contacts (emails end in `@demo.example.com`), 300 opportunities, **8 new events**, **300 registrations**.

| Event | Capacity | Seats left | Story for the demo |
|---|---|---|---|
| AI Masterclass | 60 | 0 | Oversubscribed: 63 confirmed/approved + 8 pending, special requests ON |
| Cloud Expo Bangalore | 50 | 0 | Full, no special requests: greyed out in the wizard |
| Design Jam Live | 20 | 0 | Full + VIP: 3 pending, 2 rejected |
| Robotics 101 | 50 | 28 | Half full |
| Data Science Summit | 80 | 25 | Almost full |
| Cloud Security Workshop | 40 | 2 | Book the last seats live |
| Salesforce Admin Day | 100 | 65 | Plenty of room |
| Hackathon Night | 30 | 26 | Nearly empty |

How it was loaded (and why): the org's flows email the contact on Confirmed-on-create and start an approval on Pending-on-create.
So Confirmed and Pending registrations were inserted with no status and then updated (the flows only run on create), and
Approved/Rejected were inserted directly (the outcome flow only runs on update). Result: **0 emails sent, 0 approval requests created.**
Seats were set directly. In this org the **Total Registrations** roll-up counts only Confirmed + Approved registrations.

Files: `scripts/apex/company-org/loadDemoData.apex` (has a `DRY_RUN` flag) and `removeDemoData.apex`.
To remove everything:
```powershell
sf apex run --file scripts/apex/company-org/removeDemoData.apex -o <your-org-alias>
```
That deletes only the 8 demo events (and their registrations), the demo opportunities, contacts and accounts.

---

## 6. Reports and dashboard (Lab Step 6), deployed to the "Company" org

Base URL: `https://<your-org-domain>`
Open: App Launcher -> **Reports** -> folder **Event Registration Reports**, and App Launcher -> **Dashboards** -> folder **Event Registration Dashboards**.

| Item | Direct link | What it shows (with the demo data) |
|---|---|---|
| Events - Total Count | `/lightning/r/Report/00Obm00000T1FtyEAF/view` | 15 events, grouped by Status (14 Open, 1 Closed) |
| Registrations - Total Count | `/lightning/r/Report/00Obm00000T1G5FEAV/view` | 310 registrations: Confirmed 290, Pending 12, Approved 4, Rejected 4 |
| Registrations per Event | `/lightning/r/Report/00Obm00000T1G6rEAF/view` | Matrix: Event (rows) x Status (columns) |
| Capacity vs Bookings | `/lightning/r/Report/00Obm00000T1FtxEAF/view` | Max Seats, Total Registrations, Remaining Seats and **Fill %** per event |
| Event Demand Dashboard | `/lightning/r/Dashboard/01Zbm00000BW0o9EAD/view` | All 4 reports: Total Events, Total Registrations, Registrations by Status (donut), Capacity vs Bookings (columns), Registrations per Event (stacked bars by status) |

**Open the dashboard and click Refresh** the first time, so the tiles load.

Report types used: `CustomEntity$Event__c` (Events) and `CustomEntityCustomEntity$Event__c$Registration__c` (Events with Registrations, built in because Registration is a master-detail child of Event).

Things to say:
- **Fill %** = Total Registrations / Max Seats. Above 100% means oversubscribed (in this data: AI Masterclass 105%).
- In this org the **Total Registrations** field counts only Confirmed + Approved registrations. The Registrations reports count **all** statuses (310).
- The two Registrations reports use the "Events with Registrations" type, so events with **zero** registrations (Cloud Expo, Startup Pitch Night) do not appear in them. They do appear in Capacity vs Bookings.

Files: `force-app/main/default/reports/` and `force-app/main/default/dashboards/` (deployed to the Company org only).
