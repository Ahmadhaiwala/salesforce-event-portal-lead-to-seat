/*
 * loadDemoData.apex  -  demo data for the "Company" org (<your-org>)
 *
 * Run (rehearsal, rolls everything back):
 *   sf apex run --file scripts/apex/company-org/loadDemoData.apex -o <your-org-alias>
 * To really load it, change DRY_RUN to false below and run the same command.
 * Undo:  scripts/apex/company-org/removeDemoData.apex
 *
 * Creates: 6 accounts, 120 contacts (email ends in @demo.example.com), 8 NEW events and ~300
 * registrations, each with its own Opportunity. Your existing events/registrations are not touched.
 *
 * Why the registrations are loaded in two steps:
 *   This org has flows that react to Registration status:
 *     sit_engine       (create + Confirmed)         -> seat -1, Opportunity won, EMAIL to the contact
 *     VIP_Auto_Submit  (create + Pending Approval)  -> starts the VIP Request approval process
 *     VIP_Outcome      (update to Approved/Rejected)-> seat -1, Opportunity, EMAIL C or D
 *   To avoid emailing fake people and flooding the approval queue:
 *     - Confirmed and Pending are inserted with NO status, then updated to their status
 *       (sit_engine and VIP_Auto_Submit only run on create; VIP_Prep just fills the Event Owner).
 *     - Approved and Rejected are inserted directly with that status (VIP_Outcome only runs on update).
 *   Remaining Seats is set explicitly at the end.
 */
final Boolean DRY_RUN = false;   // true = rehearsal that rolls everything back
final String MARK   = 'DEMO DATA';
final String DOMAIN = '@demo.example.com';
String likePattern  = '%' + DOMAIN;

if ([SELECT COUNT() FROM Contact WHERE Email LIKE :likePattern] > 0) {
    System.debug('Demo data is already loaded. Run removeDemoData.apex first.');
} else {
    Savepoint sp = Database.setSavepoint();

    // name, start, max seats, special requests, confirmed, pending, approved, rejected
    List<List<Object>> plan = new List<List<Object>>{
        new List<Object>{'AI Masterclass',          Datetime.newInstanceGmt(2026, 12,  8, 10,  0, 0),  60, true,  60, 8, 3, 0},
        new List<Object>{'Cloud Expo Bangalore',    Datetime.newInstanceGmt(2026, 12, 12,  9, 30, 0),  50, false, 50, 0, 0, 0},
        new List<Object>{'Design Jam Live',         Datetime.newInstanceGmt(2027,  1, 14, 14,  0, 0),  20, true,  20, 3, 0, 2},
        new List<Object>{'Robotics 101',            Datetime.newInstanceGmt(2026, 12, 18, 10,  0, 0),  50, false, 22, 0, 0, 0},
        new List<Object>{'Data Science Summit',     Datetime.newInstanceGmt(2026, 12, 22,  9,  0, 0),  80, false, 55, 0, 0, 0},
        new List<Object>{'Cloud Security Workshop', Datetime.newInstanceGmt(2027,  1, 21, 11,  0, 0),  40, false, 38, 0, 0, 0},
        new List<Object>{'Salesforce Admin Day',    Datetime.newInstanceGmt(2027,  2,  6, 10,  0, 0), 100, false, 35, 0, 0, 0},
        new List<Object>{'Hackathon Night',         Datetime.newInstanceGmt(2027,  2, 20, 18,  0, 0),  30, false,  4, 0, 0, 0}
    };

    // ---------- 0. Safety: none of these event names may already exist ----------
    List<String> planNames = new List<String>();
    for (List<Object> row : plan) { planNames.add((String) row[0]); }
    Integer clashes = [SELECT COUNT() FROM Event__c WHERE Name IN :planNames];
    if (clashes > 0) {
        System.debug('STOP: an event with one of the demo names already exists. Nothing was changed.');
    } else {

        // ---------- 1. Events ----------
        Map<String, Event__c> byName = new Map<String, Event__c>();
        List<Event__c> newEvents = new List<Event__c>();
        for (List<Object> row : plan) {
            Event__c created = new Event__c(
                Name = (String) row[0], Start_Date__c = (Datetime) row[1], Max_Seats__c = (Integer) row[2],
                Allow_Special_Requests__c = (Boolean) row[3], Status__c = 'Open');
            newEvents.add(created);
            byName.put((String) row[0], created);
        }
        insert newEvents;

        // ---------- 2. Accounts and Contacts ----------
        List<String> accountNames = new List<String>{
            'Sunrise Institute of Technology', 'Nova Analytics Pvt Ltd', 'Greenfield University',
            'BlueOrbit Systems', 'Apex Learning Hub', 'Lakeside College of Commerce'
        };
        List<Account> accounts = new List<Account>();
        for (String an : accountNames) { accounts.add(new Account(Name = an, Site = MARK)); }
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
                    // Approved / Rejected go in directly; Confirmed / Pending go in blank and are updated below
                    String insertStatus = (s == 2 || s == 3) ? statuses[s] : null;
                    regs.add(new Registration__c(
                        Event__c = ev.Id, Contact__c = c.Id, Status__c = insertStatus,
                        Event_Owner__c = UserInfo.getUserId()
                    ));
                    finalStatus.add(statuses[s]);
                }
            }
        }
        insert opps;
        for (Integer i = 0; i < regs.size(); i++) { regs[i].Opportunity__c = opps[i].Id; }
        insert regs;

        List<Registration__c> statusUpdates = new List<Registration__c>();
        for (Integer i = 0; i < regs.size(); i++) {
            if (finalStatus[i] == 'Confirmed' || finalStatus[i] == 'Pending Approval') {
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

        System.debug('SUMMARY accounts=' + accounts.size() + ' contacts=' + contacts.size()
            + ' events=' + newEvents.size() + ' registrations=' + regs.size() + ' opportunities=' + opps.size());
        System.debug('LIMITS dmlRows=' + Limits.getDmlRows() + '/' + Limits.getLimitDmlRows()
            + ' dmlStatements=' + Limits.getDmlStatements() + '/' + Limits.getLimitDmlStatements()
            + ' queries=' + Limits.getQueries() + '/' + Limits.getLimitQueries()
            + ' cpuMs=' + Limits.getCpuTime() + '/' + Limits.getLimitCpuTime());

        // Count what the org itself computed (roll-up, seats) BEFORE a possible rollback
        for (Event__c ev : [SELECT Name, Max_Seats__c, Remaining_Seats__c, Total_Registrations__c
                            FROM Event__c WHERE Name IN :planNames ORDER BY Start_Date__c]) {
            System.debug('EVENT ' + ev.Name + ' | max ' + ev.Max_Seats__c + ' | left ' + ev.Remaining_Seats__c
                + ' | registrations ' + ev.Total_Registrations__c);
        }
    }

    if (DRY_RUN) {
        Database.rollback(sp);
        System.debug('DRY RUN: everything was rolled back. Set DRY_RUN = false to keep the data.');
    } else {
        System.debug('Demo data loaded.');
    }
}
