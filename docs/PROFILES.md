# Profiles: Event Organizer, Event Approver, Normal User

Deployed to the **Company** org (`<your-org>`) on 2026-11-26. Files: `force-app/main/default/profiles/`
(`Event Organizer.profile-meta.xml`, `Event Approver.profile-meta.xml`, `Normal User.profile-meta.xml`).
All three are custom profiles on the **Salesforce** user license and show only the **Event Registration** app.

> The profiles reference fields that exist in the Company org (for example `Registration__c.Event_Owner__c`, `Lead.Qualification__c`).
> They will not deploy to the `event_registration` org as they are.

## 1. Object access (what you asked for)

C = create, R = read, E = edit, D = delete. A dash means no access. Read back from the org after deploy.

| Object | Event Organizer | Event Approver | Normal User |
|---|---|---|---|
| **Event** | C R E - (no delete) | - R - - | - R - - |
| **Registration** | C R E D | - R E - (no create, no delete) | C R - - |
| **Lead** | C R E D | none | none |
| Contact, Opportunity, Account, everything else | none | none | none |

No profile has View All or Modify All on any object.

## 2. Tab access

| Tab | Organizer | Approver | Normal User |
|---|---|---|---|
| Home | shown | shown | shown |
| Events | shown | shown | shown |
| Registrations | shown | shown | shown |
| Registration Wizard | shown | hidden | shown |
| Leads | shown | hidden | hidden |
| Reports | shown | hidden | hidden |
| Dashboards | shown | shown | hidden |
| Contacts, Opportunities, Accounts | hidden* | hidden | hidden |
| All ~330 other standard tabs (Campaigns, Cases, Chatter...) | hidden | hidden | hidden |

\* The Organizer's table gives no Contact/Opportunity/Account access, so those tabs are hidden rather than left showing an
"insufficient privileges" page. If the Organizer should see them, give them Read on those objects and switch the tabs on.

A brand-new profile switches hundreds of standard tabs on by default, so every tab that is not in the table above was set to
**Hidden** explicitly. That is why each profile file is long. One tab, `OmniSupervisor`, cannot be edited by Salesforce and stays
"default off" (hidden unless someone turns it on); it needs Omni-Channel permissions anyway.

## 3. Field access

| Field | Organizer | Approver | Normal User |
|---|---|---|---|
| Event: Allow Special Requests | edit | read | read |
| Event: Status | edit | read | read |
| Event: Remaining Seats | **edit** (updated 2026-11-26: the Organizer is the event owner and manages seats) | read | read |
| Event: Total Registrations (roll-up) | read | read | read |
| Registration: Status | edit | **edit** | read |
| Registration: Contact | edit | read | **edit** (needed to create) |
| Registration: Opportunity | edit | read | read |
| Registration: Event Owner | read | read | read |
| Lead: Qualification, Years of Experience | edit | none | none |

Why **Event Owner** is read-only for everyone: it decides who gets the approval request. **Remaining Seats** is read-only for the Approver and Normal User, because the flows maintain it. Only the **Organizer** can change it by hand, for example to add seats. Changing Max Seats does not recalculate Remaining Seats, so raise both together.
The flows still update these fields, because flows run in system context. Required fields (Max Seats, Start Date, the Event link on a
Registration) are always visible, so they are not listed in a profile.

## 4. Apex, flows and the wizard

- **Organizer** and **Normal User** have access to the Apex classes `EventController` and `RegistrationHandler`. The wizard calls both.
- The Approver has no Apex access and no wizard tab.
- `RegistrationHandler` is declared `without sharing` and does its inserts in system mode. That is what lets a Normal User register
  through the wizard even though the profile gives them **no** Lead, Contact or Opportunity access. The Apex creates those records on their behalf.

## 5. How the Approver "acts on approvals"

There is no profile permission called "approve". In this org the approval process **VIP Request** sends each request to
the **Event Owner** (`Event_Owner__c`, copied from the event's owner by the VIP Prep flow).
So a user acts on approvals when:
1. they are on the **Event Approver** profile, **and**
2. they are the **Owner** of the event the registration belongs to.

They approve or reject from the record's **Approval History** or from **Items to Approve** on the Home page. The profile gives
Read on Events (an owner needs at least Read) and Read + Edit on Registrations.
Note that the approval process locks the record for editing (`recordEditability = AdminOnly`) while a request is pending,
so "Edit" on Registrations matters mostly outside the approval itself. Approving or rejecting runs the field updates in system mode.
After a decision the **VIP Outcome** flow takes the seat and sends Email C or D.

## 6. Limits and things to be aware of

1. **"Their own" registrations for the Normal User cannot be enforced with a profile.**
   A profile controls *objects*, not *which records*. Registration is a master-detail child of Event, so it has no sharing of its
   own: whoever can read an event can read all its registrations. Event sharing is **Public Read/Write**.
   To restrict attendees to their own records you would need a different data design (for example a lookup instead of
   master-detail, Private sharing on Registration, and a sharing rule or Experience Cloud portal). Today the profile gives
   "create + read", and reads are not limited to their own rows.
2. **Do not assign `Event_Registration_Access` to these users.** That permission set grants **Modify All** on Events and
   Registrations, which would override these profiles. It is currently assigned to the admin only.
3. **Licences:** the Salesforce license has 4 seats and 2 are used, so only **2 more users** can be created on these profiles.
   There are no users on the three profiles yet.
4. **Dashboards respect the viewer.** The Event Demand Dashboard runs as the logged-in user, so an Approver sees only what their
   own access allows. Reports are hidden for the Approver and Normal User by design.
5. A Normal User sees all events' seat counts and the **Remaining Seats** and **Allow Special Requests** values (read only).

## 7. How to try them

1. Setup -> **Users** -> **New User** -> choose one of the profiles (use a real email you can open).
2. For an Approver: make that user the **Owner** of an event (Events tab -> change owner), then create a registration with status
   **Pending Approval** on that event. The request appears under **Items to Approve** for that user.
3. Use **Login** (the Login link on the user record) to see the app exactly as that user does.
4. Check: Organizer can create an Event but not delete it; Approver cannot create a Registration; Normal User sees only the Home, Events,
   Registrations and Wizard tabs.

## 8. Update: the Organizer is the event owner, seat manager and approver (2026-11-26)

Requested change: the **Event Organizer** should approve and decline requests and manage seats.

- **Seats:** the Organizer can now edit **Remaining Seats** (and Max Seats, Allow Special Requests, Status) on events.
  Events still cannot be deleted by anyone on these profiles.
- **Approve / decline:** the VIP Request approval goes to the **owner of the event**. An Organizer therefore approves or declines requests
  **for the events they own**. Nothing more is needed in the profile for that. The Event Approver profile still exists but is no longer needed for this.
- **Not covered:** an Organizer cannot approve a request for an event owned by someone else. To let any Organizer act on any request,
  change the approval step to send requests to a public group or queue of organizers instead of the Event Owner. That edits the approval process,
  so it was not done.

## 9. Demo users (created 2026-11-26)

| User | Profile | Username |
|---|---|---|
| Demo Event Organizer | Event Organizer | `demo.organizer.c2b5685374@example.com` |
| Demo Attendee | Normal User | `demo.attendee.c2b5685374@example.com` |

- The addresses end in `example.com`, a reserved domain, so **no real email was sent** and none will arrive. No passwords were set.
- To use them: Setup -> **Users** -> click the user -> **Login** (top of the record). This opens the app as that user. Click your name -> **Log out of Demo...** to return.
- This used the last 2 of the 4 Salesforce licences (4 of 4 used). To add another user, deactivate one of these first.
- Deactivate (not delete) when finished: Setup -> Users -> user -> Edit -> untick Active... or ask me to do it.

Suggested demo: log in as **Demo Event Organizer**, create an event (they become its owner). Log in as **Demo Attendee**, register for it through the
wizard. Make the event full with special requests allowed to get a Pending Approval request, which then appears under **Items to Approve** for the Organizer.
## 10. Roles (added 2026-11-26)

Files: `force-app/main/default/roles/`. Deployed to the Company org.

```
CEO  (existing)
 └─ Event Organizer     <- Demo Event Organizer
     └─ Event Approver  <- (no user yet)
         └─ Event Attendee   <- Demo Attendee
```

**What a role does and does not do**
- A role controls **which records** a user can see through the hierarchy: a user sees the records owned by users **below** them.
- A role does **not** control tabs, objects, fields or buttons. Those come only from the **profile** (and permission sets).
  So adding roles does not hide any tab. The tabs in section 2 are already enforced by the profiles.
- Today the effect is small, because Events and Leads are public read/write in this org and Registrations follow their Event.
  Roles start to matter if you later make Events or Leads Private.

Role access levels for Contact, Opportunity and Case are set to **Edit** because Salesforce does not allow a role to be lower than the org defaults.

**Check done on 2026-11-26:** the effective tabs of both demo users were read back from the org and match section 2
(Attendee: Home, Events, Registrations, Wizard. Organizer: those plus Leads, Reports, Dashboards).

## 11. Fixes after testing as the Organizer (2026-11-26)

**1. Other apps were visible.** A new profile shows all standard apps by default (the App Launcher listed Service, Sales Console, Chatter and others, 25 in all).
All three profiles now see **only the Event Registration app** (set as their default). The other apps are set to not visible in each profile file.

**2. The Organizer saw no records.** Data access was fine (checked with the org's record-access check: the Organizer can read and edit all 15 events and all
registrations, and cannot delete events). The cause was the **list views**: "All events" and "All Registrations" were saved as *My records* and not shared,
so other users could not even select them, and a new user's *Recently Viewed* is empty. Both views now show **all records** and are **shared with all internal users**.
Copies of the two list view files are in `force-app/main/default/listViews/` (kept outside `force-app` on purpose: they use field names that only exist in the Company org).

**3. Leads look empty.** All 5 leads in the org are **converted** (the wizard converts each lead into a Contact and Account). Converted leads are not shown in any list
and nobody, including admins, can open them from the Leads tab. The tab will fill up when an unconverted lead exists.

**4. Dashboards looked blank.** A dashboard page loads its tiles only after the first **Refresh**, and the Organizer has to run it once.

## 12. Event Approver: strict read-only, approves ANY event (2026-11-26)

**Profile (rebuilt).** Salesforce licence. Read-only on Events and Registrations: no create, no edit, no delete, no View All / Modify All.
Every Event and Registration field is read-only (including Registration Status). Tabs: **Home, Events, Registrations** only (~340 others hidden, including Dashboards and Reports).
Apps: **Event Registration only**. No Apex access, no report/dashboard permissions.
The Salesforce licence also gives read-only access to three unused standard objects (Contract Line Item, Quick Text, Service Contract); no tab shows them.

> A Salesforce **Platform** licence was tried first (6 seats free) and rejected: that licence switches on 47 system permissions (API access, Setup, report export, edit tasks...) and create/edit/delete on about 25 standard objects by default.
> A backup of the first version of this profile is in `company-org/backup/`.

**User.** `Demo Event Approver` (`demo.approver.c2b5685374@example.com`), role Event Approver, example.com address (no mail sent). Use Setup -> Users -> Login.
All 4 Salesforce licences are used, so **Demo Attendee was deactivated** to free one. Reactivate it only after deactivating another user.

**Approving any event.** The VIP Request approval process used to send every request only to the **owner of the event**.
It now sends each new request to **both** the event owner **and** the Demo Event Approver (step renamed "Event Owner or Approver Review"; first response wins).
So the Approver can approve or decline requests for **every** event, whoever owns it. Copy of the process: `force-app/main/default/approvalProcesses/`; original before the change: `company-org/backup/`.
- Approving or declining does not need Edit permission: the process updates the status in system mode.
- Requests created **before** this change (2 were pending) keep their old approver (the event owner) and will not appear for the new user.
- To add another approver, add them as a named user on that step. (Salesforce does not allow role- or group-based approvers in an approval process; queues need an ownable object, which Registration is not.)

## 13. Event Approver can use the Registration Wizard (2026-11-26)

Added to the Event Approver profile: the **Registration Wizard** tab (visible) and access to the Apex classes `EventController` and `RegistrationHandler` that the wizard calls.
The Approver's tabs are now **Events, Registrations, Registration Wizard** in the Event Registration app (Home was removed from the app's menu earlier the same day).

Deliberate exception to "read-only": the wizard's Apex runs `without sharing`, in system mode, and creates the Lead/Contact/Opportunity/Registration on the person's behalf.
So the Approver still **cannot** create, edit or delete a Registration by hand (no New button, no pencil), but **can** submit a registration **through the wizard**.
If the Approver submits a request for a full event, it goes to the same approvers, which includes themselves.
