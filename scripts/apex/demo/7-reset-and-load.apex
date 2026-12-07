// Wipes ALL event data and loads a fresh, dashboard-ready set, with dates counted from today.
// Run with: sf apex run -f scripts/apex/demo/7-reset-and-load.apex -o <org>
// Set DRY_RUN to true to try it: everything is rolled back at the end and only the counts are printed.
//
// WIPED: every booking (all Opportunities, they are all bookings) with its quotes, price lines and tickets (Orders); the payments;
//        the events (Product2 with a Start Date) and the Event Tickets and Early Bird price books; ALL leads, contacts and accounts.
// KEPT:  users, setup, the sample products (no Start Date), the old Event/Registration/Seat/Venue data.
//
// LOADED (the bookings are created WITHOUT their event and the event is attached afterwards, so the seat flows do not take
// seats or send emails during the load; the seats left on each event are then set directly):
//   - 17 events from 3 weeks ago to 3 months ahead, priced, with an Early Bird price for the far ones
//   - 60 contacts at 10 companies, and 20 people who came in as leads and were converted (their own "(Individual)" account)
//   - bookings in every stage: Closed Won - Paid (accepted quote, ticket, payment), Closed Won (draft quote, ticket),
//     approved and pending special requests (sent to approval), rejected, abandoned and failed payments, interest-list entries
//   - open leads for people waiting on a request or turned away from a full event
Boolean DRY_RUN = true;
Boolean failed = false;

Savepoint sp = Database.setSavepoint();
try {
    // ====================================================== 1. WIPE ======================================================
    // every opportunity: all of them are bookings (the ones whose event was deleted in an earlier reload have lost their Event)
    List<Opportunity> eventOpps = [SELECT Id FROM Opportunity];
    // the tickets are the Orders whose PO Number is a registration number (REG-...)
    List<Order> orders = [SELECT Id, Status FROM Order WHERE PoNumber LIKE 'REG-%'];
    for (Order o : orders) { o.Status = 'Draft'; }   // an activated ticket cannot be deleted
    update orders;
    delete orders;
    delete eventOpps;                                          // quotes and price lines go with them
    delete [SELECT Id FROM Payment__c];
    delete [SELECT Id FROM Product2 WHERE Start_Date__c != null];
    delete [SELECT Id FROM Pricebook2 WHERE Name IN (:EventPricing.PRICEBOOK_NAME, :EventPricing.EARLY_BIRD_NAME)];
    delete [SELECT Id FROM Lead];
    delete [SELECT Id FROM Contact];
    delete [SELECT Id FROM Account];
    System.debug('RESET wiped: events=' + [SELECT COUNT() FROM Product2 WHERE Start_Date__c != null]
        + ' bookings=' + [SELECT COUNT() FROM Opportunity WHERE Event__c != null] + ' contacts=' + [SELECT COUNT() FROM Contact]
        + ' leads=' + [SELECT COUNT() FROM Lead] + ' accounts=' + [SELECT COUNT() FROM Account]);

    // ====================================================== 2. PEOPLE ======================================================
    Database.DMLOptions dml = new Database.DMLOptions();
    dml.DuplicateRuleHeader.allowSave = true;

    List<String> companies = new List<String>{ 'BlueOrbit Systems', 'Greenfield University', 'Apex Learning Hub', 'Lakeside College of Commerce',
        'Nimbus Cloud Partners', 'Quantum Retail', 'Orbit Health', 'Vertex Finance', 'Kite Analytics', 'Maple Logistics' };
    List<Account> accs = new List<Account>();
    for (String c : companies) { accs.add(new Account(Name = c)); }
    insert accs;

    List<String> first = new List<String>{ 'Aarav','Vivaan','Aditya','Arjun','Rohan','Karan','Neel','Yash','Dev','Kabir','Ishaan','Reyansh','Aman','Rahul','Vikram',
        'Ananya','Diya','Isha','Kavya','Meera','Nisha','Priya','Riya','Saanvi','Tara','Zoya','Aisha','Pooja','Sneha','Divya' };
    List<String> last = new List<String>{ 'Sharma','Patel','Mehta','Reddy','Iyer','Nair','Gupta','Joshi','Singh','Khan','Verma','Shah','Desai','Kulkarni','Bose' };
    List<String> jobs = new List<String>{ 'Software Developer','Salesforce Developer','Salesforce Admin','Business Analyst','Data Analyst / Scientist','QA / Test Engineer','Project / Product Manager','Team Lead / Manager','Consultant','Freelancer' };
    List<String> quals = new List<String>{ 'B.Tech / B.E.','BCA','B.Sc','MCA','MBA','M.Tech / M.E.','B.Com','Diploma' };

    // 60 people who belong to a company
    List<Contact> people = new List<Contact>();
    for (Integer i = 0; i < 60; i++) {
        String f = first.get(Math.mod(i * 7, first.size()));
        String l = last.get(Math.mod(i * 4 + (i / 30), last.size()));
        people.add(new Contact(FirstName = f, LastName = l, Email = (f + '.' + l + (i + 1)).toLowerCase() + '@demo.example.com',
            AccountId = accs.get(Math.mod(i, accs.size())).Id, Title = jobs.get(Math.mod(i * 3, jobs.size())),
            Qualification__c = quals.get(Math.mod(i * 5, quals.size())), Years_of_Experience__c = Math.mod(i * 7, 14) + 1,
            Phone = '+91 98' + String.valueOf(10000000 + i * 7919).left(8)));
    }
    insert people;

    // 20 individuals who first came in as leads and were converted (this is what a real booking does)
    List<Lead> converting = new List<Lead>();
    for (Integer i = 60; i < 80; i++) {
        String f = first.get(Math.mod(i * 7, first.size()));
        String l = last.get(Math.mod(i * 4 + (i / 30), last.size()));
        converting.add(new Lead(FirstName = f, LastName = l, Email = (f + '.' + l + (i + 1)).toLowerCase() + '@demo.example.com',
            Company = f + ' ' + l + ' (Individual)', Title = jobs.get(Math.mod(i * 3, jobs.size())),
            Qualification__c = quals.get(Math.mod(i * 5, quals.size())), Years_of_Experience__c = Math.mod(i * 7, 14) + 1,
            Phone = '+91 98' + String.valueOf(10000000 + i * 7919).left(8), LeadSource = 'Web'));
    }
    Database.insert(converting, dml);
    String convertedStatus = [SELECT MasterLabel FROM LeadStatus WHERE IsConverted = true LIMIT 1].MasterLabel;
    List<Database.LeadConvert> converts = new List<Database.LeadConvert>();
    for (Lead ld : converting) {
        Database.LeadConvert lc = new Database.LeadConvert();
        lc.setLeadId(ld.Id);
        lc.setDoNotCreateOpportunity(true);
        lc.setConvertedStatus(convertedStatus);
        converts.add(lc);
    }
    Database.convertLead(converts, dml);

    List<Contact> pool = [SELECT Id, FirstName, LastName, Email, AccountId, Account.Name FROM Contact ORDER BY Email];
    Integer N = pool.size();

    // ====================================================== 3. EVENTS ======================================================
    // name, capacity, days from today (negative = already happened), hour, special requests, ticket price, tagline, bookings
    // bookings: CODE:seats,seats|CODE:...   P paid online, W booked without online payment, V approved request, A request waiting,
    //           R request rejected, X payment link ran out, F payment failed, I interest list (contact), N interest list (not a contact)
    List<List<Object>> plan = new List<List<Object>>{
        new List<Object>{'Cloud Security Workshop', 32, -21, 11, false, 1299, 'Lock down your org, step by step', 'P:5,5,4,3,2|W:4,3,2|X:2'},
        new List<Object>{'Intro to Flows (online)', 100, -12, 15, false, 199, 'Automate your first process', 'P:1,1,1,1,1,1,1,1,1,1,1,1,1,1,1|W:1,1,1,1,1,1,1,1|X:1'},
        new List<Object>{'Hackathon Night', 50, -5, 18, false, 249, '24 hours, one big idea', 'P:5,5,5,5,5,5|W:5,5,3|X:2'},
        new List<Object>{'AI Masterclass', 18, 2, 10, true, 1499, 'Build with the latest models', 'P:5,5,3|W:5|A:2,3|R:2'},
        new List<Object>{'Robotics 101', 50, 3, 10, false, 599, 'Hands-on build day for beginners', 'P:4,3,5,2,4,4|W:3,5,2|X:2|F:1'},
        new List<Object>{'Cloud Expo Bangalore', 74, 5, 9, false, 999, 'The cloud, in one day', 'P:5,5,5,5,5,5,5,5,5,5|W:5,5,5,5,4|I:2,3,1|N:2,4,1'},
        new List<Object>{'Design Jam Live', 18, 6, 14, true, 799, 'Make something together', 'P:5,4,3|W:3,2|A:2'},
        new List<Object>{'Data Science Summit', 196, 9, 9, false, 1999, 'Talks, labs and networking', 'P:5,5,5,5,4,5,5,3,5,5|W:5,4,5,3,5,2,5,4|X:3,2'},
        new List<Object>{'Salesforce Admin Day', 74, 12, 10, true, 899, 'A full day of clicks, not code', 'P:5,5,5,5,5,5,5,5|W:5,5,5,5,5,5,5,4|V:2|A:3,2,4|R:3|X:1'},
        new List<Object>{'Experience Cloud Meetup', 18, 13, 17, true, 299, 'Build sites people love', 'P:5,5,3|W:3|A:2'},
        new List<Object>{'Apex Bootcamp', 32, 20, 10, false, 1499, 'Learn Apex from scratch', 'P:5,5,4|W:3|X:2'},
        new List<Object>{'Data Cloud Deep Dive', 74, 28, 11, false, 1199, 'Unify your customer data', 'P:5,5,5,5,5|W:4,3|X:2'},
        new List<Object>{'Women in Tech Summit', 196, 35, 9, true, 699, 'Stories, skills, community', 'P:5,5,5,5,5,5,5,5|W:4,4,3|A:2'},
        new List<Object>{'Admin Appreciation Day', 50, 42, 10, false, 0, 'A thank-you for the people who keep orgs running', 'W:5,5,4,3,2,5'},
        new List<Object>{'Spring Hackathon', 32, 55, 9, false, 349, 'Build fast, demo faster', 'P:5,5,5,5|W:5,5,5,2|I:2,1|N:3,2'},
        new List<Object>{'Product Launch Night', 196, 70, 19, true, 499, 'Be the first to see what is next', 'P:5,5,5,3|W:2,2'},
        new List<Object>{'Payment Test Event', 20, 90, 10, false, 10, 'A Rs 10 ticket for testing payments', ''}
    };

    Id ownerId = UserInfo.getUserId();
    for (User u : [SELECT Id FROM User WHERE Username LIKE 'demo.organizer.%' AND IsActive = true LIMIT 1]) { ownerId = u.Id; }
    Datetime now0 = Datetime.now();
    List<Product2> events = new List<Product2>();
    for (List<Object> row : plan) {
        Integer days = (Integer) row[2];
        Datetime start = Datetime.newInstance(Date.today().addDays(days), Time.newInstance((Integer) row[3], 0, 0, 0));
        events.add(new Product2(Name = (String) row[0], IsActive = true, Max_Seats__c = (Integer) row[1], Start_Date__c = start,
            Allow_Special_Requests__c = (Boolean) row[4], Tagline__c = (String) row[6],
            Description = (String) row[6] + '. A demo event with a ticket price, bookings in every stage and a few that need approval.',
            Status__c = days < 0 ? 'Closed' : 'Open', Event_Owner__c = ownerId));
    }
    insert events;

    // price books: Event Tickets for everyone, Early Bird (80%) for the events that are 14+ days away
    Pricebook2 tickets = new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true,
        Description = 'One price per ticket for each event. Quotes and booking amounts are priced from here.');
    Pricebook2 early = new Pricebook2(Name = EventPricing.EARLY_BIRD_NAME, IsActive = true,
        Description = 'Cheaper tickets for people who book at least two weeks ahead.');
    insert new List<Pricebook2>{ tickets, early };
    Id standardId = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1].Id;
    List<PricebookEntry> standardEntries = new List<PricebookEntry>();
    List<PricebookEntry> ticketEntries = new List<PricebookEntry>();
    List<PricebookEntry> earlyEntries = new List<PricebookEntry>();
    Map<Id, Decimal> priceOf = new Map<Id, Decimal>();
    for (Integer i = 0; i < plan.size(); i++) {
        Decimal price = (Integer) plan.get(i)[5];
        Id evId = events.get(i).Id;
        priceOf.put(evId, price);
        standardEntries.add(new PricebookEntry(Pricebook2Id = standardId, Product2Id = evId, UnitPrice = price, IsActive = true));
        ticketEntries.add(new PricebookEntry(Pricebook2Id = tickets.Id, Product2Id = evId, UnitPrice = price, IsActive = true));
        if (price > 0 && (Integer) plan.get(i)[2] >= 14) {
            earlyEntries.add(new PricebookEntry(Pricebook2Id = early.Id, Product2Id = evId, UnitPrice = (price * 0.80).setScale(0, RoundingMode.HALF_UP), IsActive = true));
        }
    }
    insert standardEntries;
    insert ticketEntries;
    insert earlyEntries;

    // ====================================================== 4. BOOKINGS ======================================================
    Map<String, String> stageOf = new Map<String, String>{ 'P' => 'Closed Won - Paid', 'W' => 'Closed Won', 'V' => 'Closed Won', 'A' => 'Pending Special Approval',
        'R' => 'Closed Lost', 'X' => 'Closed Lost', 'F' => 'Closed Lost', 'I' => 'Closed Lost', 'N' => 'Closed Lost' };
    Map<String, String> statusOf = new Map<String, String>{ 'P' => 'Confirmed', 'W' => 'Confirmed', 'V' => 'Approved', 'A' => 'Pending Approval',
        'R' => 'Rejected', 'X' => 'Abandoned', 'F' => 'Abandoned', 'I' => 'Interest List', 'N' => 'Interest List' };
    Map<String, String> lossOf = new Map<String, String>{ 'R' => 'Rejected', 'X' => 'Abandoned', 'F' => 'Payment Failed', 'I' => 'Event Full', 'N' => 'Event Full' };
    Boolean backdate = Schema.sObjectType.Opportunity.fields.CreatedDate.isCreateable();

    List<Opportunity> bookings = new List<Opportunity>();
    List<String> codeOf = new List<String>();
    List<Id> eventOfBooking = new List<Id>();
    List<Lead> leads = new List<Lead>();
    Set<String> leadEmails = new Set<String>();
    List<Product2> seatUpdates = new List<Product2>();
    List<String> strangerFirst = new List<String>{ 'Tanvi', 'Harsh', 'Mitali', 'Sagar', 'Kriti', 'Dhruv', 'Anjali', 'Pranav' };
    Integer stranger = 0;

    for (Integer idx = 0; idx < plan.size(); idx++) {
        List<Object> row = plan.get(idx);
        Product2 ev = events.get(idx);
        String evName = (String) row[0];
        Datetime start = ev.Start_Date__c;
        Integer taken = 0;
        Integer pi = 0;
        Integer base = Math.mod(idx * 13, N);
        String spec = (String) row[7];
        if (String.isNotBlank(spec)) {
            for (String part : spec.split('\\|')) {
                String code = part.substringBefore(':');
                for (String s : part.substringAfter(':').split(',')) {
                    Integer seats = Integer.valueOf(s);
                    Opportunity o;
                    if (code == 'N') {
                        // someone who is not a contact: an open lead and an Interest List entry with no attendee
                        String f = strangerFirst.get(Math.mod(stranger, strangerFirst.size()));
                        String em = (f + '.' + evName.deleteWhitespace() + stranger).toLowerCase() + '@demo.example.com';
                        stranger++;
                        leads.add(new Lead(FirstName = f, LastName = 'Visitor' + stranger, Email = em, Company = f + ' Visitor' + stranger + ' (Individual)',
                            Status = 'Open - Not Contacted', LeadSource = 'Web', Description = 'Interested in: ' + evName));
                        o = new Opportunity(Name = (f + ' Visitor' + stranger + ' - ' + evName).left(120), CloseDate = start.date());
                    } else {
                        Contact c = pool.get(Math.mod(base + pi++, N));
                        o = new Opportunity(Name = (c.FirstName + ' ' + c.LastName + ' - ' + evName).left(120), AccountId = c.AccountId,
                            Attendee__c = c.Id, CloseDate = start.date());
                        // people waiting on, or turned down for, a special request stay open leads
                        if ((code == 'A' || code == 'R') && leadEmails.add(c.Email)) {
                            leads.add(new Lead(FirstName = c.FirstName, LastName = c.LastName, Email = c.Email, Company = c.Account.Name,
                                Status = 'Open - Not Contacted', LeadSource = 'Web',
                                Description = (code == 'A' ? 'Special request pending approval: ' : 'Special request rejected: ') + evName));
                        }
                    }
                    o.StageName = stageOf.get(code);
                    o.Registration_Status__c = statusOf.get(code);
                    o.put('Loss_Reason__c', lossOf.get(code));   // by name: the admin has no field access to it, and this runs without it
                    if (code != 'I' && code != 'N') { o.Seat_Count__c = seats; }
                    if (code == 'P') { o.Payment_Status__c = 'Paid'; }
                    if (code == 'X' || code == 'F') { o.Payment_Status__c = 'Unpaid'; }
                    if (backdate) {
                        // made over the weeks before the event (never in the future)
                        Integer ahead = Math.max(1, Math.min(49, ((Integer) row[2]) + 21));
                        Integer daysAgo = Math.min(ahead, Math.mod(idx * 7 + bookings.size() * 3, 49) + 1);
                        o.put('CreatedDate', now0.addDays(-daysAgo).addHours(-Math.mod(bookings.size(), 11)));
                    }
                    bookings.add(o);
                    codeOf.add(code);
                    eventOfBooking.add(ev.Id);
                    if (code == 'P' || code == 'W') { taken += seats; }   // approved requests on a full event add to it without a seat count change
                }
            }
        }
        seatUpdates.add(new Product2(Id = ev.Id, Remaining_Seats__c = Math.max(0, ((Integer) row[1]) - taken)));
    }

    // 1. insert without the event (no rule or flow acts yet), 2. attach the event
    insert bookings;
    for (Integer i = 0; i < bookings.size(); i++) { bookings.get(i).Event__c = eventOfBooking.get(i); }
    update bookings;   // the Opportunity VIP Prep flow adds the Event Owner to the pending ones
    update seatUpdates;
    Database.insert(leads, dml);

    // 3. price what was booked or asked for (a price line and a Quote); interest, rejected, abandoned and failed are not priced
    List<Opportunity> toPrice = new List<Opportunity>();
    for (Integer i = 0; i < bookings.size(); i++) {
        String code = codeOf.get(i);
        if (code == 'P' || code == 'W' || code == 'V' || code == 'A') { toPrice.add(bookings.get(i)); }
    }
    Integer priced = EventPricing.priceBookings([SELECT Id, Name, Event__c, Seat_Count__c, Attendee__c, CloseDate FROM Opportunity WHERE Id IN :toPrice]);

    // 4. paid bookings: the Quote is accepted. Booked and approved ones get a ticket (an activated Order)
    Set<Id> paidIds = new Set<Id>();
    Set<Id> ticketIds = new Set<Id>();
    for (Integer i = 0; i < bookings.size(); i++) {
        String code = codeOf.get(i);
        if (code == 'P') { paidIds.add(bookings.get(i).Id); }
        if (code == 'P' || code == 'W' || code == 'V') { ticketIds.add(bookings.get(i).Id); }
    }
    List<Quote> quotes = [SELECT Id FROM Quote WHERE OpportunityId IN :paidIds];
    for (Quote q : quotes) { q.Status = 'Accepted'; }
    update quotes;
    Integer tickets2 = TicketService.issue(ticketIds);

    // 5. the payments behind the paid, abandoned and failed bookings
    Map<Id, Opportunity> fresh = new Map<Id, Opportunity>([SELECT Id, Amount, Registration_Ref__c, Seat_Count__c, Event__c FROM Opportunity WHERE Id IN :bookings]);
    Map<Id, String> emailOf = new Map<Id, String>();
    for (Contact c : pool) { emailOf.put(c.Id, c.Email); }
    List<Payment__c> payments = new List<Payment__c>();
    for (Integer i = 0; i < bookings.size(); i++) {
        String code = codeOf.get(i);
        if (code != 'P' && code != 'X' && code != 'F') { continue; }
        Opportunity o = fresh.get(bookings.get(i).Id);
        Decimal amount = code == 'P' ? o.Amount : priceOf.get(o.Event__c) * o.Seat_Count__c;
        String email = emailOf.get(bookings.get(i).Attendee__c);
        payments.add(new Payment__c(
            Status__c = code == 'P' ? 'Booked' : (code == 'X' ? 'Expired' : 'Failed'),
            Event__c = o.Event__c, Opportunity__c = code == 'P' ? o.Id : null, Seat_Count__c = o.Seat_Count__c, Email__c = email, Amount__c = amount,
            Reference__c = 'DEMO' + String.valueOf(i).leftPad(4, '0'), Razorpay_Link_Id__c = 'plink_demo' + i,
            Razorpay_Payment_Id__c = code == 'P' ? 'pay_demo' + i : null,
            Paid_On__c = code == 'P' ? Datetime.now().addDays(-Math.mod(i, 20)) : null,
            Failure_Reason__c = code == 'F' ? 'The bank declined the payment.' : null));
    }
    insert payments;

    // 6. requests waiting for approval go to the approver
    List<Approval.ProcessSubmitRequest> requests = new List<Approval.ProcessSubmitRequest>();
    for (Integer i = 0; i < bookings.size(); i++) {
        if (codeOf.get(i) == 'A') {
            Approval.ProcessSubmitRequest r = new Approval.ProcessSubmitRequest();
            r.setObjectId(bookings.get(i).Id);
            r.setSubmitterId(UserInfo.getUserId());
            r.setProcessDefinitionNameOrId('Event_Request_Approval');
            r.setComments('Demo request: the event is full.');
            requests.add(r);
        }
    }
    if (!requests.isEmpty()) { Approval.process(requests); }

    System.debug('RESET loaded: events=' + events.size() + ' contacts=' + [SELECT COUNT() FROM Contact] + ' bookings=' + bookings.size()
        + ' priced=' + priced + ' tickets=' + tickets2 + ' payments=' + payments.size() + ' leads=' + [SELECT COUNT() FROM Lead]
        + ' approvals=' + requests.size() + ' backdated=' + backdate);
    for (AggregateResult ar : [SELECT StageName s, COUNT(Id) n FROM Opportunity WHERE Event__c != null GROUP BY StageName]) {
        System.debug('RESET stage ' + ar.get('s') + ' = ' + ar.get('n'));
    }
    System.debug('RESET quotes=' + [SELECT COUNT() FROM Quote] + ' accepted=' + [SELECT COUNT() FROM Quote WHERE Status = 'Accepted']
        + ' orders=' + [SELECT COUNT() FROM Order] + ' converted leads=' + [SELECT COUNT() FROM Lead WHERE IsConverted = true]);
} catch (Exception e) {
    Database.rollback(sp);
    System.debug('RESET FAILED, rolled back: ' + e.getTypeName() + ': ' + e.getMessage() + ' at ' + e.getStackTraceString());
    failed = true;
}
if (DRY_RUN && !failed) {
    Database.rollback(sp);
    System.debug('RESET dry run: everything above was rolled back');
}
