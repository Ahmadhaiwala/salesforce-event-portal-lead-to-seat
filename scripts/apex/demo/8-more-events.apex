// Adds more demo events (no bookings) so the calendar on the site has enough to scroll through.
// Safe to run on top of the existing demo data: it only inserts. Events are Product2 with a Start Date, so
// 0-wipe-demo-data.apex and 7-reset-and-load.apex remove them too.
//
// Run: sf apex run -f scripts/apex/demo/8-more-events.apex
//
// name, capacity, days from today, hour, special requests, ticket price, tagline, seats already taken
{
    List<List<Object>> plan = new List<List<Object>>{
        new List<Object>{'Lightning Web Components Lab', 40, 4, 11, false, 799, 'Build your first component', 12},
        new List<Object>{'Flow Builder Clinic', 30, 4, 15, false, 399, 'Bring a process, leave with a flow', 30},
        new List<Object>{'Careers in Salesforce', 120, 7, 17, false, 0, 'Meet people who do the job', 45},
        new List<Object>{'Agentforce Hands-on', 60, 8, 10, true, 1799, 'Build an AI agent on your own data', 60},
        new List<Object>{'Integration Patterns Workshop', 36, 10, 10, false, 1299, 'APIs, events and callouts', 9},
        new List<Object>{'Community Coffee Meetup', 25, 11, 9, false, 0, 'Chat, coffee and swapping tips', 4},
        new List<Object>{'Security and Sharing Deep Dive', 45, 14, 14, false, 999, 'Who can see what, and why', 20},
        new List<Object>{'Reports and Dashboards Day', 80, 16, 10, false, 599, 'Turn data into answers', 31},
        new List<Object>{'Certification Study Jam', 50, 18, 18, true, 249, 'Prepare together for the exam', 47},
        new List<Object>{'Mobile Apps with Salesforce', 35, 21, 11, false, 899, 'Take your org on the road', 5},
        new List<Object>{'Nonprofit Cloud Roundtable', 28, 24, 15, false, 0, 'Ideas that help communities', 11},
        new List<Object>{'DevOps and Release Day', 55, 26, 10, false, 1099, 'Ship changes without the fear', 22},
        new List<Object>{'Pardot and Marketing Summit', 150, 30, 9, false, 1499, 'Campaigns that actually convert', 98},
        new List<Object>{'Women in Data Breakfast', 40, 33, 8, true, 199, 'Talks and a good breakfast', 40},
        new List<Object>{'Apex Testing Masterclass', 45, 38, 10, false, 1199, 'Write tests you can trust', 16},
        new List<Object>{'Customer Success Forum', 90, 45, 13, false, 449, 'Keep customers for good', 27},
        new List<Object>{'Industry Cloud Showcase', 110, 52, 11, true, 699, 'Real stories from real teams', 64},
        new List<Object>{'Spring Demo Day', 200, 58, 16, false, 0, 'Show what you built this season', 71}
    };

    Id ownerId = UserInfo.getUserId();
    for (User u : [SELECT Id FROM User WHERE Username LIKE 'demo.organizer.%' AND IsActive = true LIMIT 1]) { ownerId = u.Id; }

    List<Product2> events = new List<Product2>();
    for (List<Object> row : plan) {
        Datetime start = Datetime.newInstance(Date.today().addDays((Integer) row[2]), Time.newInstance((Integer) row[3], 0, 0, 0));
        Integer cap = (Integer) row[1];
        events.add(new Product2(Name = (String) row[0], IsActive = true, Max_Seats__c = cap, Start_Date__c = start,
            Allow_Special_Requests__c = (Boolean) row[4], Tagline__c = (String) row[6],
            Description = (String) row[6] + '. A demo event with a ticket price.',
            Status__c = 'Open', Event_Owner__c = ownerId,
            Remaining_Seats__c = Math.max(0, cap - (Integer) row[7])));
    }
    insert events;

    Id standardId = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1].Id;
    Id ticketsId = [SELECT Id FROM Pricebook2 WHERE Name = :EventPricing.PRICEBOOK_NAME LIMIT 1].Id;
    Id earlyId = [SELECT Id FROM Pricebook2 WHERE Name = :EventPricing.EARLY_BIRD_NAME LIMIT 1].Id;
    List<PricebookEntry> standardEntries = new List<PricebookEntry>();
    List<PricebookEntry> ticketEntries = new List<PricebookEntry>();
    List<PricebookEntry> earlyEntries = new List<PricebookEntry>();
    for (Integer i = 0; i < plan.size(); i++) {
        Decimal price = (Integer) plan.get(i)[5];
        Id evId = events.get(i).Id;
        standardEntries.add(new PricebookEntry(Pricebook2Id = standardId, Product2Id = evId, UnitPrice = price, IsActive = true));
        ticketEntries.add(new PricebookEntry(Pricebook2Id = ticketsId, Product2Id = evId, UnitPrice = price, IsActive = true));
        if (price > 0 && (Integer) plan.get(i)[2] >= 14) {
            earlyEntries.add(new PricebookEntry(Pricebook2Id = earlyId, Product2Id = evId, UnitPrice = (price * 0.80).setScale(0, RoundingMode.HALF_UP), IsActive = true));
        }
    }
    insert standardEntries;
    insert ticketEntries;
    insert earlyEntries;
    System.debug('MORE EVENTS added: ' + events.size());
}
