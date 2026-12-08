// Adds ONE finished event and ONE paid booking on it for a person, so My tickets has a "Completed" ticket to show.
// The event is Closed and started three weeks ago, so it never appears on the public event page.
// Safe to run again: it does nothing if the event is already there. Removed by 0-wipe-demo-data.apex like the rest.
//
// Change the email below to use another person (they must already exist as a Contact).
// Run: sf apex run -f scripts/apex/demo/9-past-event-booking.apex
{
    String email = 'haiwalaahmad7@gmail.com';
    String eventName = 'Salesforce Admin Bootcamp';
    Integer seats = 2;
    Decimal price = 499;

    if ([SELECT COUNT() FROM Product2 WHERE Name = :eventName AND Start_Date__c != null] > 0) {
        System.debug('PAST EVENT already there, nothing added');
        return;
    }
    List<Contact> people = [SELECT Id, FirstName, LastName, AccountId FROM Contact WHERE Email = :email ORDER BY CreatedDate DESC LIMIT 1];
    if (people.isEmpty()) {
        System.debug('PAST EVENT: no Contact with ' + email + ', nothing added');
        return;
    }
    Contact c = people[0];

    Id ownerId = UserInfo.getUserId();
    for (User u : [SELECT Id FROM User WHERE Username LIKE 'demo.organizer.%' AND IsActive = true LIMIT 1]) { ownerId = u.Id; }

    Datetime start = Datetime.newInstance(Date.today().addDays(-21), Time.newInstance(10, 0, 0, 0));
    Product2 ev = new Product2(Name = eventName, IsActive = true, Max_Seats__c = 40, Start_Date__c = start,
        Allow_Special_Requests__c = false, Tagline__c = 'Admin skills from day one',
        Description = 'A finished demo event, so My tickets has a past ticket to show.',
        Status__c = 'Closed', Event_Owner__c = ownerId, Remaining_Seats__c = 40 - seats);
    insert ev;

    Id standardId = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1].Id;
    Id ticketsId = [SELECT Id FROM Pricebook2 WHERE Name = :EventPricing.PRICEBOOK_NAME LIMIT 1].Id;
    insert new List<PricebookEntry>{
        new PricebookEntry(Pricebook2Id = standardId, Product2Id = ev.Id, UnitPrice = price, IsActive = true),
        new PricebookEntry(Pricebook2Id = ticketsId, Product2Id = ev.Id, UnitPrice = price, IsActive = true)
    };

    // like the other demo bookings: made without the event first, then the event is attached, so no seat flow runs
    Opportunity o = new Opportunity(
        Name = (c.FirstName + ' ' + c.LastName + ' - ' + eventName).left(120),
        AccountId = c.AccountId, CloseDate = start.date(), StageName = 'Closed Won',
        Attendee__c = c.Id, Seat_Count__c = seats, Registration_Status__c = 'Confirmed',
        Payment_Status__c = 'Paid', Amount = price * seats);
    insert o;
    o.Event__c = ev.Id;
    update o;
    System.debug('PAST EVENT added: ' + eventName + ', booking for ' + email);
}
