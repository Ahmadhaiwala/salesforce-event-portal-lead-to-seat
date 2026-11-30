/*
 * loadDemoData.apex - fills the Event Registration org with realistic demo data.
 *
 * Run:     sf apex run --file scripts/apex/loadDemoData.apex -o vscodeOrg
 * Undo:    sf apex run --file scripts/apex/removeDemoData.apex -o vscodeOrg
 *
 * What it creates: 6 accounts, 120 contacts (emails end in @demo.example.com),
 * 8 events, and ~233 registrations, each with its own Opportunity.
 *
 * No emails are sent: every registration is inserted as "Pending Approval" (the Seat_Engine
 * flow only reacts to Confirmed-on-create) and then moved to its real status. Because of that,
 * Remaining Seats is set explicitly at the end instead of by the flow.
 *
 * Safe to run once. If demo contacts already exist it does nothing.
 */
final String MARK   = 'DEMO DATA';
final String DOMAIN = '@demo.example.com';
String likePattern  = '%' + DOMAIN;

if ([SELECT COUNT() FROM Contact WHERE Email LIKE :likePattern] > 0) {
    System.debug('Demo data is already loaded. Run removeDemoData.apex first.');
} else {

    // name, start, max seats, special requests, confirmed, pending, approved, rejected
    List<List<Object>> plan = new List<List<Object>>{
        new List<Object>{'AI Bootcamp',            Datetime.newInstanceGmt(2026, 12,  5, 10, 0, 0),  60, true,  60, 8, 3, 0},
        new List<Object>{'Cloud Expo',             Datetime.newInstanceGmt(2026, 12, 20,  9, 30, 0),  2, false,  2, 0, 0, 0},
        new List<Object>{'Design Jam',             Datetime.newInstanceGmt(2027,  1, 12, 14, 0, 0),   1, true,   1, 2, 0, 0},
        new List<Object>{'Robotics 101',           Datetime.newInstanceGmt(2026, 12, 10, 10, 0, 0),  50, false, 22, 0, 0, 0},
        new List<Object>{'Data Science Summit',    Datetime.newInstanceGmt(2026, 12, 15,  9, 0, 0),  80, false, 55, 0, 0, 3},
        new List<Object>{'Cloud Security Workshop',Datetime.newInstanceGmt(2027,  1, 20, 11, 0, 0),  40, false, 38, 0, 0, 0},
        new List<Object>{'Salesforce Admin Day',   Datetime.newInstanceGmt(2027,  2,  5, 10, 0, 0), 100, false, 35, 0, 0, 0},
        new List<Object>{'Hackathon Night',        Datetime.newInstanceGmt(2027,  2, 20, 18, 0, 0),  30, false,  4, 0, 0, 0}
    };

    // ---------- 1. Events (reuse the 3 you already have, create the rest) ----------
    Map<String, Event__c> byName = new Map<String, Event__c>();
    for (Event__c found : [SELECT Id, Name FROM Event__c]) {
        byName.put(found.Name, found);
    }
    List<Event__c> toInsert = new List<Event__c>();
    List<Event__c> toUpdate = new List<Event__c>();
    for (List<Object> row : plan) {
        String eventName = (String) row[0];
        Datetime startAt = (Datetime) row[1];
        Integer maxSeats = (Integer) row[2];
        Boolean special  = (Boolean) row[3];
        if (byName.containsKey(eventName)) {
            Event__c current = new Event__c(Id = byName.get(eventName).Id, Start_DateTime__c = startAt,
                Max_Seats__c = maxSeats, Allow_Special_Requests__c = special, Status__c = 'Open');
            toUpdate.add(current);
        } else {
            Event__c fresh = new Event__c(Name = eventName, Start_DateTime__c = startAt,
                Max_Seats__c = maxSeats, Allow_Special_Requests__c = special, Status__c = 'Open');
            toInsert.add(fresh);
            byName.put(eventName, fresh);
        }
    }
    if (!toInsert.isEmpty()) { insert toInsert; }
    if (!toUpdate.isEmpty()) { update toUpdate; }

    // ---------- 2. Accounts and Contacts ----------
    List<String> accountNames = new List<String>{
        'Sunrise Institute of Technology', 'Nova Analytics Pvt Ltd', 'Greenfield University',
        'BlueOrbit Systems', 'Apex Learning Hub', 'Lakeside College of Commerce'
    };
    List<Account> accounts = new List<Account>();
    for (String an : accountNames) {
        accounts.add(new Account(Name = an, Site = MARK));
    }
    insert accounts;

    List<String> firsts = new List<String>{'Aisha','Rohan','Priya','Arjun','Sneha','Vikram','Ananya','Karan','Meera','Rahul',
                                           'Isha','Dev','Nisha','Kabir','Tara','Aman','Diya','Yash','Riya','Neel'};
    List<String> lasts  = new List<String>{'Khan','Sharma','Patel','Mehta','Iyer','Singh','Nair','Gupta','Shah','Reddy','Joshi','Verma','Desai'};
    List<Contact> contacts = new List<Contact>();
    for (Integer i = 0; i < 120; i++) {
        String f = firsts[Math.mod(i, firsts.size())];
        String l = lasts[Math.mod(i, lasts.size())];
        contacts.add(new Contact(
            FirstName = f, LastName = l,
            Email = (f + '.' + l + i).toLowerCase() + DOMAIN,
            Phone = '98765' + String.valueOf(10000 + i),
            Title = 'Student',
            AccountId = accounts[Math.mod(i, accounts.size())].Id
        ));
    }
    insert contacts;

    // ---------- 3. Opportunities and Registrations ----------
    List<String> statuses = new List<String>{'Confirmed', 'Pending Approval', 'Approved', 'Rejected'};
    List<String> stages   = new List<String>{'Closed Won', 'Prospecting', 'Closed Won', 'Closed Lost'};
    List<Opportunity> opps = new List<Opportunity>();
    List<Registration__c> regs = new List<Registration__c>();
    List<String> finalStatus = new List<String>();
    Integer cursor = 0;

    for (List<Object> row : plan) {
        Event__c ev = byName.get((String) row[0]);
        List<Integer> counts = new List<Integer>{ (Integer) row[4], (Integer) row[5], (Integer) row[6], (Integer) row[7] };
        for (Integer s = 0; s < 4; s++) {
            for (Integer n = 0; n < counts[s]; n++) {
                Contact c = contacts[Math.mod(cursor, contacts.size())];
                cursor++;
                opps.add(new Opportunity(
                    Name = ev.Name + ' - ' + c.FirstName + ' ' + c.LastName,
                    StageName = stages[s],
                    CloseDate = ((Datetime) row[1]).dateGmt(),
                    AccountId = c.AccountId,
                    NextStep = MARK
                ));
                regs.add(new Registration__c(
                    Event__c = ev.Id, Contact__c = c.Id, Email__c = c.Email,
                    First_Name__c = c.FirstName, Status__c = 'Pending Approval'
                ));
                finalStatus.add(statuses[s]);
            }
        }
    }
    insert opps;
    for (Integer i = 0; i < regs.size(); i++) {
        regs[i].Opportunity__c = opps[i].Id;
    }
    insert regs;

    // Move to the real status (this does NOT fire the seat/email flow; Approved fires the trigger)
    List<Registration__c> statusUpdates = new List<Registration__c>();
    for (Integer i = 0; i < regs.size(); i++) {
        if (finalStatus[i] != 'Pending Approval') {
            statusUpdates.add(new Registration__c(Id = regs[i].Id, Status__c = finalStatus[i]));
        }
    }
    update statusUpdates;

    // ---------- 4. Seats left = capacity - confirmed - approved (never below 0) ----------
    List<Event__c> seatUpdates = new List<Event__c>();
    for (List<Object> row : plan) {
        Integer left = (Integer) row[2] - (Integer) row[4] - (Integer) row[6];
        seatUpdates.add(new Event__c(Id = byName.get((String) row[0]).Id, Remaining_Seats__c = left < 0 ? 0 : left));
    }
    update seatUpdates;

    System.debug('Demo data loaded: ' + accounts.size() + ' accounts, ' + contacts.size() + ' contacts, '
        + byName.size() + ' events, ' + regs.size() + ' registrations.');
}
