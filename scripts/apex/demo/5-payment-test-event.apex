// Adds one cheap event (Rs 10) for trying online payment with Razorpay test mode. Safe to run twice: it does nothing if the event exists.
// Run with: sf apex run -f scripts/apex/demo/5-payment-test-event.apex -o <org>

String eventName = 'Payment Test Event';
if ([SELECT COUNT() FROM Product2 WHERE Name = :eventName] > 0) {
    System.debug('D5 the event already exists');
} else {
    Product2 ev = new Product2(Name = eventName, IsActive = true, Max_Seats__c = 20, Start_Date__c = Datetime.newInstanceGmt(2027, 1, 30, 10, 0, 0),
        Allow_Special_Requests__c = false, Tagline__c = 'A Rs 10 ticket for testing payments',
        Description = 'A small test event with a ten rupee ticket, used to try the Razorpay payment flow.',
        Status__c = 'Open', Event_Owner__c = UserInfo.getUserId());
    insert ev;

    List<Pricebook2> books = [SELECT Id FROM Pricebook2 WHERE Name = :EventPricing.PRICEBOOK_NAME LIMIT 1];
    Pricebook2 book = books.isEmpty() ? new Pricebook2(Name = EventPricing.PRICEBOOK_NAME, IsActive = true) : books[0];
    if (books.isEmpty()) { insert book; }
    Id standardId = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1].Id;
    insert new PricebookEntry(Pricebook2Id = standardId, Product2Id = ev.Id, UnitPrice = 10, IsActive = true);
    insert new PricebookEntry(Pricebook2Id = book.Id, Product2Id = ev.Id, UnitPrice = 10, IsActive = true);
    System.debug('D5 created ' + eventName + ' at Rs 10 with 20 seats');
}
