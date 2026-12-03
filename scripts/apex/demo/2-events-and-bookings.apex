// Creates the 16 demo events (Product2) and their bookings (Opportunity).
// Run 1-people.apex first. Run with: sf apex run -f scripts/apex/demo/2-events-and-bookings.apex -o <org>
//
// A booking is an Opportunity (Event__c = the event, Attendee__c = the person, Seat_Count__c, Registration_Status__c).
// The Opportunity flows would take seats and send emails the moment a booking is created, so the load avoids them:
//   1. the bookings are inserted WITHOUT the event (the flows and rules only act on bookings that have one),
//   2. the event is attached by an update (nothing there fires for these statuses),
//   3. the seats left on each event are then set directly.
// Every event gets a ticket price and the paid bookings get a ticket line and a Quote (see EventPricing).
// Pending bookings are finally submitted to the Event Request Approval process, so the approver has real requests.

List<Integer> none = new List<Integer>();
// name, max seats, start, special requests, tagline, description, confirmed bookings (seats each), pending, approved, rejected, ticket price (rupees, 0 = free)
List<List<Object>> plan = new List<List<Object>>{
 new List<Object>{'AI Masterclass',18,Datetime.newInstanceGmt(2026,12,3,10,0,0),true,'Build with the latest models','A hands-on morning with prompt design, agents and live demos. Bring a laptop. Small room, so seats go fast.',new List<Integer>{5,5,5,3},new List<Integer>{2,3,1,2},new List<Integer>{2},new List<Integer>{1},1499},
 new List<Object>{'Cloud Expo Bangalore',74,Datetime.newInstanceGmt(2026,12,5,9,30,0),false,'The cloud, in one day','Keynotes, partner booths and customer stories from teams running on the cloud. Lunch included.',new List<Integer>{5,5,5,5,5,5,5,5,5,5,5,5,5,5,4},none,none,none,999},
 new List<Object>{'Robotics 101',50,Datetime.newInstanceGmt(2026,12,8,10,0,0),false,'Hands-on build day for beginners','Build and program a small robot from a kit. No experience needed.',new List<Integer>{4,3,5,2,4,4},none,none,none,599},
 new List<Object>{'Data Science Summit',196,Datetime.newInstanceGmt(2026,12,12,9,0,0),false,'Talks, labs and networking','Two tracks of talks, a model-building lab and a networking evening.',new List<Integer>{5,4,5,3,5,2,5,4,5,5,3,5,4,5},none,none,none,1999},
 new List<Object>{'Design Jam Live',18,Datetime.newInstanceGmt(2026,12,12,14,0,0),true,'Make something together','A four-hour design sprint in small teams. Show and tell at the end.',new List<Integer>{5,5,3},new List<Integer>{2},none,none,799},
 new List<Object>{'Cloud Security Workshop',32,Datetime.newInstanceGmt(2026,12,18,11,0,0),false,'Lock down your org, step by step','Permissions, sharing and monitoring, with exercises on a practice org.',new List<Integer>{5,5,5,5,5,5},none,none,none,1299},
 new List<Object>{'Salesforce Admin Day',74,Datetime.newInstanceGmt(2026,12,20,10,0,0),true,'A full day of clicks, not code','Flows, reports, security and release tips for admins at every level.',new List<Integer>{4,5,3,4,5,2,5,4},new List<Integer>{3},none,none,899},
 new List<Object>{'Hackathon Night',50,Datetime.newInstanceGmt(2026,12,27,18,0,0),false,'24 hours, one big idea','Teams of up to five build and demo a working prototype overnight.',new List<Integer>{5,5,5,5,5,5,5,5,5,5},none,none,none,249},
 new List<Object>{'Intro to Flows (online)',100,Datetime.newInstanceGmt(2027,1,6,15,0,0),false,'Automate your first process','A live online session. One seat per person.',new List<Integer>{1,1,1,1,1,1,1,1,1,1,1,1},none,none,none,199},
 new List<Object>{'Apex Bootcamp',32,Datetime.newInstanceGmt(2027,1,9,10,0,0),false,'Learn Apex from scratch','Variables to triggers in one day, with a small project to take home.',none,none,none,none,1499},
 new List<Object>{'Experience Cloud Meetup',18,Datetime.newInstanceGmt(2027,1,14,17,30,0),true,'Build sites people love','Lightning talks and a Q&A panel on building public sites.',new List<Integer>{5,5,5,3},new List<Integer>{2,2},none,new List<Integer>{3},299},
 new List<Object>{'Data Cloud Deep Dive',74,Datetime.newInstanceGmt(2027,1,21,11,0,0),false,'Unify your customer data','Identity resolution, segments and activation, with a live walkthrough.',new List<Integer>{5,5,5,5,5},none,none,none,1199},
 new List<Object>{'Women in Tech Summit',196,Datetime.newInstanceGmt(2027,2,4,9,30,0),true,'Stories, skills, community','Talks, mentoring circles and a career fair.',new List<Integer>{5,5,5,5,5,5,5,5},none,none,none,699},
 new List<Object>{'Admin Appreciation Day',50,Datetime.newInstanceGmt(2027,2,18,10,0,0),false,'A thank-you for the people who keep orgs running','Games, lunch and a few surprises for admins.',new List<Integer>{5,5},none,none,none,0},
 new List<Object>{'Spring Hackathon',32,Datetime.newInstanceGmt(2027,3,6,9,0,0),false,'Build fast, demo faster','A one-day hackathon with prizes for the best demos.',new List<Integer>{3},none,none,none,349},
 new List<Object>{'Product Launch Night',196,Datetime.newInstanceGmt(2027,3,20,19,0,0),true,'Be the first to see what is next','An evening launch with demos, drinks and a Q&A.',none,none,none,none,499}
};

List<Contact> pool = [SELECT Id, FirstName, LastName, Email, AccountId, Account.Name FROM Contact WHERE Email LIKE '%@demo.example.com' ORDER BY Email];
Integer N = pool.size();
if (N == 0) {
    System.debug('D2 no demo people found: run 1-people.apex first');
} else if ([SELECT COUNT() FROM Product2 WHERE Start_Date__c != null] > 0) {
    System.debug('D2 events already exist: run 0-wipe-demo-data.apex first');
} else {
    // ---- the events. The Product2 Init Seats flow starts each one with all its seats free. ----
    List<Product2> events = new List<Product2>();
    for (List<Object> row : plan) {
        events.add(new Product2(Name = (String) row[0], IsActive = true, Max_Seats__c = (Integer) row[1], Start_Date__c = (Datetime) row[2],
            Allow_Special_Requests__c = (Boolean) row[3], Tagline__c = (String) row[4], Description = (String) row[5],
            Status__c = 'Open', Event_Owner__c = UserInfo.getUserId()));
    }
    insert events;

    // ---- the ticket prices: the "Event Tickets" price book, one entry per event (a Standard Price Book entry comes first) ----
    List<Pricebook2> books = [SELECT Id FROM Pricebook2 WHERE Name = :EventPricing.PRICEBOOK_NAME LIMIT 1];
    Pricebook2 book = books.isEmpty()
        ? new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true, Description = 'One price per ticket for each event. Quotes and booking amounts are priced from here.')
        : books[0];
    if (books.isEmpty()) { insert book; }
    Id standardId = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1].Id;
    List<PricebookEntry> standardEntries = new List<PricebookEntry>();
    List<PricebookEntry> ticketEntries = new List<PricebookEntry>();
    for (Integer i = 0; i < plan.size(); i++) {
        Decimal price = (Integer) plan.get(i)[10];
        standardEntries.add(new PricebookEntry(Pricebook2Id = standardId, Product2Id = events.get(i).Id, UnitPrice = price, IsActive = true));
        ticketEntries.add(new PricebookEntry(Pricebook2Id = book.Id, Product2Id = events.get(i).Id, UnitPrice = price, IsActive = true));
    }
    insert standardEntries;
    insert ticketEntries;

    List<Opportunity> allBookings = new List<Opportunity>();
    List<Id> eventOfBooking = new List<Id>();
    List<Lead> leads = new List<Lead>();
    Set<String> leadEmails = new Set<String>();   // one lead per person: skip people who already have one
    for (Lead existing : [SELECT Email FROM Lead WHERE Email LIKE '%@demo.example.com']) { leadEmails.add(existing.Email.toLowerCase()); }
    List<Product2> seatUpdates = new List<Product2>();
    Set<Id> pendingIds = new Set<Id>();

    for (Integer idx = 0; idx < plan.size(); idx++) {
        List<Object> row = plan.get(idx);
        Product2 ev = events.get(idx);
        String evName = (String) row[0];
        Datetime start = (Datetime) row[2];
        List<List<Integer>> groups = new List<List<Integer>>{ (List<Integer>) row[6], (List<Integer>) row[7], (List<Integer>) row[8], (List<Integer>) row[9] };
        List<String> statusOf = new List<String>{ 'Confirmed', 'Pending Approval', 'Approved', 'Rejected' };
        List<String> stageOf = new List<String>{ 'Closed Won', 'Prospecting', 'Closed Won', 'Closed Lost' };

        Integer base = Math.mod(idx * 13, N);
        Integer pi = 0;
        Integer seatsTaken = 0;
        for (Integer g = 0; g < groups.size(); g++) {
            for (Integer seats : groups.get(g)) {
                Contact c = pool.get(Math.mod(base + pi++, N));
                allBookings.add(new Opportunity(
                    Name = (c.FirstName + ' ' + c.LastName + ' - ' + evName).left(120),
                    AccountId = c.AccountId, CloseDate = start.date(), StageName = stageOf.get(g),
                    Attendee__c = c.Id, Seat_Count__c = seats, Registration_Status__c = statusOf.get(g)));
                eventOfBooking.add(ev.Id);
                if (g == 0 || g == 2) { seatsTaken += seats; }   // confirmed and approved bookings hold their seats
                // people waiting on, or turned down for, a special request stay open leads
                if ((g == 1 || g == 3) && leadEmails.add(c.Email.toLowerCase())) {
                    leads.add(new Lead(FirstName = c.FirstName, LastName = c.LastName, Email = c.Email, Company = c.Account.Name,
                        Status = 'Open - Not Contacted', LeadSource = 'Web', Description = 'Special request pending approval: ' + evName));
                }
            }
        }
        seatUpdates.add(new Product2(Id = ev.Id, Remaining_Seats__c = Math.max(0, ((Integer) row[1]) - seatsTaken)));
    }

    // 1. insert without the event (no flow or rule acts yet), 2. attach the event
    insert allBookings;
    for (Integer i = 0; i < allBookings.size(); i++) { allBookings.get(i).Event__c = eventOfBooking.get(i); }
    update allBookings;   // the Opportunity VIP Prep flow adds the Event Owner to the pending ones
    update seatUpdates;

    Database.DMLOptions dml = new Database.DMLOptions();
    dml.DuplicateRuleHeader.allowSave = true;
    Database.insert(leads, dml);

    // 3. price the bookings: a ticket line (seats x price) and a Quote on every confirmed, approved and pending one.
    //    Done before the approval step, because a booking waiting for approval is locked. Free events get no line.
    List<Opportunity> toPrice = new List<Opportunity>();
    for (Opportunity o : allBookings) {
        if (o.Registration_Status__c != 'Rejected') { toPrice.add(o); }
    }
    Integer priced = EventPricing.priceBookings(toPrice);

    // 4. pending bookings go to the approval process, in the Event Owner's name
    List<Approval.ProcessSubmitRequest> requests = new List<Approval.ProcessSubmitRequest>();
    for (Opportunity o : allBookings) {
        if (o.Registration_Status__c == 'Pending Approval') {
            Approval.ProcessSubmitRequest r = new Approval.ProcessSubmitRequest();
            r.setObjectId(o.Id);
            r.setSubmitterId(UserInfo.getUserId());
            r.setProcessDefinitionNameOrId('Event_Request_Approval');
            r.setComments('Demo request: the event is full.');
            requests.add(r);
        }
    }
    if (!requests.isEmpty()) { Approval.process(requests); }

    System.debug('D2 events=' + events.size() + ' bookings=' + allBookings.size() + ' leads=' + leads.size() + ' submitted=' + requests.size() + ' priced=' + priced);
}
