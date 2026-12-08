// Adds ONE approved request that is waiting for payment, so My tickets shows a "Pay now" ticket to try.
// It books one seat on the first open, priced, upcoming event, for a person who is already a Contact.
// Needs online payment switched on (Razorpay_Config__mdt Default, Enabled) or the ticket shows no Pay now button.
// Safe to run again: it does nothing if that person already has an approved unpaid booking. Removed by 0-wipe-demo-data.apex.
//
// Change the email below to use another person.
// Run: sf apex run -f scripts/apex/demo/10-approved-unpaid-booking.apex
{
    String email = 'haiwalaahmad7@gmail.com';

    List<Contact> people = [SELECT Id, FirstName, LastName, AccountId FROM Contact WHERE Email = :email ORDER BY CreatedDate DESC LIMIT 1];
    if (people.isEmpty()) {
        System.debug('PAY DEMO: no Contact with ' + email + ', nothing added');
        return;
    }
    Contact c = people[0];
    if ([SELECT COUNT() FROM Opportunity WHERE Attendee__c = :c.Id AND Registration_Status__c = 'Approved' AND Payment_Status__c = 'Unpaid'] > 0) {
        System.debug('PAY DEMO: already has an approved unpaid booking, nothing added');
        return;
    }

    // an open, upcoming event this person has no live booking on yet, with a ticket price
    Set<Id> taken = new Set<Id>();
    for (Opportunity o : [SELECT Event__c FROM Opportunity WHERE Attendee__c = :c.Id AND Event__c != null]) {
        taken.add(o.Event__c);
    }
    Product2 ev;
    Decimal price;
    for (Product2 p : [
        SELECT Id, Name, Start_Date__c FROM Product2
        WHERE Status__c = 'Open' AND IsActive = true AND Start_Date__c > :Datetime.now() AND Id NOT IN :taken
        ORDER BY Start_Date__c LIMIT 20
    ]) {
        PricebookEntry e = EventPricing.entriesFor(new Set<Id>{ p.Id }).get(p.Id);
        if (EventPricing.isPriced(e)) {
            ev = p;
            price = e.UnitPrice;
            break;
        }
    }
    if (ev == null) {
        System.debug('PAY DEMO: no open priced event without a booking for this person, nothing added');
        return;
    }

    // like the other demo bookings: made without the event first, then the event is attached, so no seat flow runs
    Opportunity o = new Opportunity(
        Name = (c.FirstName + ' ' + c.LastName + ' - ' + ev.Name).left(120),
        AccountId = c.AccountId, CloseDate = ev.Start_Date__c.date(), StageName = 'Quote Sent',
        Attendee__c = c.Id, Seat_Count__c = 1, Registration_Status__c = 'Approved',
        Payment_Status__c = 'Unpaid', Amount = price);
    insert o;
    o.Event__c = ev.Id;
    update o;
    System.debug('PAY DEMO added: ' + ev.Name + ' for ' + email + ', ' + price + ' to pay');
}
