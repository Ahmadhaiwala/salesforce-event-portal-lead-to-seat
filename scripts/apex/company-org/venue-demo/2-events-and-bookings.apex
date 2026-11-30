final Integer FROM_I = @FROM@;
final Integer TO_I = @TO@;

List<Integer> none = new List<Integer>();
// name, venue, start, special requests, tagline, description, confirmed bookings (seats each), pending, approved, rejected, typed max seats (no venue)
List<List<Object>> plan = new List<List<Object>>{
 new List<Object>{'AI Masterclass','Studio Room',Datetime.newInstanceGmt(2026,12,3,10,0,0),true,'Build with the latest models','A hands-on morning with prompt design, agents and live demos. Bring a laptop. Small room, so seats go fast.',new List<Integer>{5,5,5,3},new List<Integer>{2,3,1,2},new List<Integer>{2},new List<Integer>{1},null},
 new List<Object>{'Cloud Expo Bangalore','Grand Hall',Datetime.newInstanceGmt(2026,12,5,9,30,0),false,'The cloud, in one day','Keynotes, partner booths and customer stories from teams running on the cloud. Lunch included.',new List<Integer>{5,5,5,5,5,5,5,5,5,5,5,5,5,5,4},none,none,none,null},
 new List<Object>{'Robotics 101','Workshop Loft',Datetime.newInstanceGmt(2026,12,8,10,0,0),false,'Hands-on build day for beginners','Build and program a small robot from a kit. No experience needed.',new List<Integer>{4,3,5,2,4,4},none,none,none,null},
 new List<Object>{'Data Science Summit','Summit Arena',Datetime.newInstanceGmt(2026,12,12,9,0,0),false,'Talks, labs and networking','Two tracks of talks, a model-building lab and a networking evening.',new List<Integer>{5,4,5,3,5,2,5,4,5,5,3,5,4,5},none,none,none,null},
 new List<Object>{'Design Jam Live','Studio Room',Datetime.newInstanceGmt(2026,12,12,14,0,0),true,'Make something together','A four-hour design sprint in small teams. Show and tell at the end.',new List<Integer>{5,5,3},new List<Integer>{2},none,none,null},
 new List<Object>{'Cloud Security Workshop','Innovation Lab',Datetime.newInstanceGmt(2026,12,18,11,0,0),false,'Lock down your org, step by step','Permissions, sharing and monitoring, with exercises on a practice org.',new List<Integer>{5,5,5,5,5,5},none,none,none,null},
 new List<Object>{'Salesforce Admin Day','Grand Hall',Datetime.newInstanceGmt(2026,12,20,10,0,0),true,'A full day of clicks, not code','Flows, reports, security and release tips for admins at every level.',new List<Integer>{4,5,3,4,5,2,5,4},new List<Integer>{3},none,none,null},
 new List<Object>{'Hackathon Night','Workshop Loft',Datetime.newInstanceGmt(2026,12,27,18,0,0),false,'24 hours, one big idea','Teams of up to five build and demo a working prototype overnight.',new List<Integer>{5,5,5,5,5,5,5,5,5,5},none,none,none,null},
 new List<Object>{'Intro to Flows (online)',null,Datetime.newInstanceGmt(2027,1,6,15,0,0),false,'Automate your first process','A live online session. One seat per person, no seat map.',new List<Integer>{1,1,1,1,1,1,1,1,1,1,1,1},none,none,none,100},
 new List<Object>{'Apex Bootcamp','Innovation Lab',Datetime.newInstanceGmt(2027,1,9,10,0,0),false,'Learn Apex from scratch','Variables to triggers in one day, with a small project to take home.',none,none,none,none,null},
 new List<Object>{'Experience Cloud Meetup','Studio Room',Datetime.newInstanceGmt(2027,1,14,17,30,0),true,'Build sites people love','Lightning talks and a Q&A panel on building public sites.',new List<Integer>{5,5,5,3},new List<Integer>{2,2},none,new List<Integer>{3},null},
 new List<Object>{'Data Cloud Deep Dive','Grand Hall',Datetime.newInstanceGmt(2027,1,21,11,0,0),false,'Unify your customer data','Identity resolution, segments and activation, with a live walkthrough.',new List<Integer>{5,5,5,5,5},none,none,none,null},
 new List<Object>{'Women in Tech Summit','Summit Arena',Datetime.newInstanceGmt(2027,2,4,9,30,0),true,'Stories, skills, community','Talks, mentoring circles and a career fair.',new List<Integer>{5,5,5,5,5,5,5,5},none,none,none,null},
 new List<Object>{'Admin Appreciation Day','Workshop Loft',Datetime.newInstanceGmt(2027,2,18,10,0,0),false,'A thank-you for the people who keep orgs running','Games, lunch and a few surprises for admins.',new List<Integer>{5,5},none,none,none,null},
 new List<Object>{'Spring Hackathon','Innovation Lab',Datetime.newInstanceGmt(2027,3,6,9,0,0),false,'Build fast, demo faster','A one-day hackathon with prizes for the best demos.',new List<Integer>{3},none,none,none,null},
 new List<Object>{'Product Launch Night','Summit Arena',Datetime.newInstanceGmt(2027,3,20,19,0,0),true,'Be the first to see what is next','An evening launch with demos, drinks and a Q&A.',none,none,none,none,null}
};

List<Contact> pool = [SELECT Id, FirstName, LastName, Email, AccountId, Account.Name FROM Contact WHERE Email LIKE '%@demo.example.com' ORDER BY Email];
Integer N = pool.size();
Map<String, Id> venueIds = new Map<String, Id>();
for (Venue__c vv : [SELECT Id, Name FROM Venue__c]) { venueIds.put(vv.Name, vv.Id); }

for (Integer idx = FROM_I; idx <= TO_I && idx < plan.size(); idx++) {
    List<Object> row = plan.get(idx);
    String evName = (String) row[0];
    String venueName = (String) row[1];
    List<Integer> conf = (List<Integer>) row[6];
    List<Integer> pend = (List<Integer>) row[7];
    List<Integer> appr = (List<Integer>) row[8];
    List<Integer> rej = (List<Integer>) row[9];
    Event__c ev = new Event__c(Name = evName, Start_Date__c = (Datetime) row[2], Status__c = 'Open', Allow_Special_Requests__c = (Boolean) row[3],
        Tagline__c = (String) row[4], Description__c = (String) row[5]);
    if (venueName != null) { ev.Venue__c = venueIds.get(venueName); } else { ev.Max_Seats__c = (Integer) row[10]; }
    insert ev;
    ev = [SELECT Id, Max_Seats__c, Venue__c, Start_Date__c FROM Event__c WHERE Id = :ev.Id];

    List<Seat__c> seats = ev.Venue__c == null ? new List<Seat__c>() : [SELECT Id, Name FROM Seat__c WHERE Venue__c = :ev.Venue__c ORDER BY Row__c, Number__c];
    Integer confSeats = 0;
    for (Integer c : conf) { confSeats += c; }
    Integer gapsLeft = ev.Venue__c == null ? 0 : seats.size() - confSeats;

    // who books what
    Integer base = Math.mod(idx * 13, N);
    Integer pi = 0;
    List<Contact> who = new List<Contact>();
    List<Integer> cnt = new List<Integer>();
    List<String> stat = new List<String>();   // C = confirmed, P = pending, A = approved, R = rejected
    for (Integer c : conf) { who.add(pool.get(Math.mod(base + pi++, N))); cnt.add(c); stat.add('C'); }
    for (Integer c : pend) { who.add(pool.get(Math.mod(base + pi++, N))); cnt.add(c); stat.add('P'); }
    for (Integer c : appr) { who.add(pool.get(Math.mod(base + pi++, N))); cnt.add(c); stat.add('A'); }
    for (Integer c : rej) { who.add(pool.get(Math.mod(base + pi++, N))); cnt.add(c); stat.add('R'); }

    List<Opportunity> opps = new List<Opportunity>();
    for (Integer i = 0; i < who.size(); i++) {
        String s = stat.get(i);
        opps.add(new Opportunity(Name = (who.get(i).FirstName + ' ' + who.get(i).LastName + ' - ' + evName).left(120), AccountId = who.get(i).AccountId,
            CloseDate = ev.Start_Date__c.date(),
            StageName = (s == 'C' || s == 'A') ? 'Closed Won' : (s == 'P' ? 'Prospecting' : 'Closed Lost')));
    }
    insert opps;
    List<OpportunityContactRole> ocrs = new List<OpportunityContactRole>();
    for (Integer i = 0; i < who.size(); i++) {
        ocrs.add(new OpportunityContactRole(OpportunityId = opps.get(i).Id, ContactId = who.get(i).Id, Role = 'Attendee', IsPrimary = true));
    }
    insert ocrs;

    // seat blocks for confirmed bookings (consecutive seats; a few gaps on events that are not full)
    Integer cursor = 0;
    List<List<Seat__c>> blocks = new List<List<Seat__c>>();
    for (Integer i = 0; i < conf.size(); i++) {
        List<Seat__c> block = new List<Seat__c>();
        if (!seats.isEmpty()) {
            Integer gap = Math.min(Math.mod(i, 3), gapsLeft);
            gapsLeft -= gap;
            cursor += gap;
            for (Integer k = 0; k < cnt.get(i); k++) { block.add(seats.get(cursor + k)); }
            cursor += cnt.get(i);
        }
        blocks.add(block);
    }

    List<Registration__c> regs = new List<Registration__c>();
    for (Integer i = 0; i < who.size(); i++) {
        String s = stat.get(i);
        Registration__c r = new Registration__c(Event__c = ev.Id, Contact__c = who.get(i).Id, Opportunity__c = opps.get(i).Id, Seat_Count__c = cnt.get(i));
        // Status defaults to Confirmed, which would start the seat-engine flow (email + seat count). Insert as Approved or Rejected
        // instead (those flows only run on UPDATE), then move Confirmed and Pending bookings to their real status afterwards.
        r.Status__c = (s == 'R') ? 'Rejected' : 'Approved';
        if (s == 'C' && i < blocks.size() && !blocks.get(i).isEmpty()) {
            List<String> labels = new List<String>();
            for (Seat__c st : blocks.get(i)) { labels.add(st.Name); }
            r.Seat_Labels__c = String.join(labels, ', ');
        }
        regs.add(r);
    }
    insert regs;   // confirmed and pending are inserted without a status on purpose (see below)

    List<Registration__c> setStatus = new List<Registration__c>();
    for (Integer i = 0; i < regs.size(); i++) {
        String s = stat.get(i);
        if (s == 'C') { setStatus.add(new Registration__c(Id = regs.get(i).Id, Status__c = 'Confirmed')); }
        if (s == 'P') { setStatus.add(new Registration__c(Id = regs.get(i).Id, Status__c = 'Pending Approval')); }
    }
    update setStatus;   // update, not create: the seat-engine flow and the approval start-up flow only run on create

    List<Registration_Seat__c> held = new List<Registration_Seat__c>();
    for (Integer i = 0; i < conf.size(); i++) {
        for (Seat__c st : blocks.get(i)) {
            held.add(new Registration_Seat__c(Registration__c = regs.get(i).Id, Event__c = ev.Id, Seat__c = st.Id, Seat_Key__c = String.valueOf(ev.Id) + '-' + String.valueOf(st.Id)));
        }
    }
    insert held;

    // open leads for people waiting on, or turned down for, a special request
    Map<Id, String> regNames = new Map<Id, String>();
    for (Registration__c r : [SELECT Id, Name FROM Registration__c WHERE Event__c = :ev.Id]) { regNames.put(r.Id, r.Name); }
    List<Lead> leads = new List<Lead>();
    for (Integer i = 0; i < who.size(); i++) {
        String s = stat.get(i);
        if (s == 'P' || s == 'R') {
            Contact c = who.get(i);
            leads.add(new Lead(FirstName = c.FirstName, LastName = c.LastName, Email = c.Email, Company = c.Account.Name, Status = 'Open - Not Contacted', LeadSource = 'Web',
                Description = 'Special request pending approval: ' + evName + ' (' + regNames.get(regs.get(i).Id) + ')'));
        }
    }
    Database.DMLOptions dml = new Database.DMLOptions();
    dml.DuplicateRuleHeader.allowSave = true;
    Database.insert(leads, dml);

    // seats left (Approved requests on a full event add no seat)
    Decimal max = ev.Max_Seats__c;
    Decimal used = ev.Venue__c == null ? conf.size() : confSeats;
    update new Event__c(Id = ev.Id, Remaining_Seats__c = Math.max(0, max - used));
    System.debug('D2 ' + evName + ' max=' + max + ' booked=' + used + ' regs=' + regs.size() + ' leads=' + leads.size());
}
